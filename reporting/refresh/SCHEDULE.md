# Refresh schedule and recovery

When the reporting layer is refreshed, how fresh the reports are, how long it takes, and what to do when something
goes wrong. Written for whoever is on duty; no knowledge of the SQL is needed. The steps themselves:
[`refresh_flow.md`](refresh_flow.md). The reasoning: [ADR 0005](../../decisions/0005-refresh-and-concurrency.md).

**4× is the scale-up script's default; 12× is three times that default** (554,752 and 1,664,256 visits).

## Schedule

| Job | When | Command | What it reloads |
| --- | --- | --- | --- |
| Nightly refresh | every night, 02:00 | `reporting/refresh/refresh.sh healthtech nightly` | every patient with a visit admitted in the last 31 days or still open, plus the provider change check |
| Weekly full reload | Sunday, 03:00 | `reporting/refresh/refresh.sh healthtech weekly_full` | every patient, plus the provider change check (catches corrections to older visits) |

Both run outside business hours, when the DBA allows analytical load on the server. They read the clinical
tables (SELECT only) and never change them.

The host's `cron` runs them (no new product). Example crontab on the database host, from the repository folder:

```cron
# m  h  dom mon dow  command
  0  2  *   *   *    cd /opt/healthtech && reporting/refresh/refresh.sh healthtech nightly     >> logs/refresh.log 2>&1
  0  3  *   *   0    cd /opt/healthtech && reporting/refresh/refresh.sh healthtech weekly_full >> logs/refresh.log 2>&1
 30  6  *   *   *    cd /opt/healthtech && improvement/monitor/monitor.sh healthtech --quiet
```

The last line is the trust monitor (`improvement/README.md`): every morning after the refresh it checks that the
refresh succeeded, the data is fresh and complete, and the reports match the detail; with `--quiet` it prints
(and cron emails) only when something is AMBER or RED.

If the Sunday nightly were still running at 03:00, the weekly run would stop at once with `REFRESH SKIPPED`
(the lock, ADR 0005) and change nothing; the nightly takes about 3.5 minutes at 12× (below), so this won't happen
in practice.

## Freshness promise

**The reports show the data as of the end of the previous day.** Every report shows "data as of" from the last
successful run:

```sql
-- What: the latest admission date the last successful refresh loaded, and when that refresh finished.
-- Why:  printed as "data as of" on every report, so nobody mistakes old numbers for today's.
SELECT data_through AS data_as_of, finished_at AS refreshed_at
FROM reporting.refresh_log
WHERE status = 'success'
ORDER BY run_id DESC
LIMIT 1;
```

Readers never wait for a refresh: until it commits they keep seeing the previous data; at commit the new data
appears all at once.

## How long it takes

Measured on the lab's container (1 CPU, 1 GB RAM, default settings), wall clock for the whole command. The nightly
was run as of 2026-09-01, so its 31-day window covers the last month of the extract (a realistic night).
Outputs: `reporting/results/<scale>/refresh_nightly.txt`, `refresh_weekly.txt`, `build_output.txt`.

| Scale | Nightly refresh | Patients / visits reloaded | Weekly full reload | First build (once) |
| --- | --- | --- | --- | --- |
| 1× | 12.6 s | 5,253 / 37,960 | 30.4 s | 23.4 s |
| 4× | 56.0 s | 21,012 / 151,840 | 2 min 57 s | 1 min 32 s |
| 12× | 3 min 26 s | 63,036 / 455,520 | 9 min 47 s | 7 min 30 s |

These include rebuilding the four pre-computed tables (ADR 0003) on every run, which is what makes the four
questions answer in milliseconds; without them the nightly took 2 min 12 s and the weekly 6 min 43 s at 12×.

The nightly reloads the **whole history** of every patient touched in the last 31 days (about a quarter of all
visits for a month's window), because a new visit can change older visits' flags, and then rebuilds the four
pre-computed tables; that is why it takes minutes at 12× rather than seconds. The weekly run takes longer than a first build because it deletes every row before
re-inserting it, so that readers can keep reading during the run. Both fit comfortably in a night.

## Before the first refresh: a request for the DBA

ADR 0005 says the refresh should log in as a role that can only **read** `clinical`, so it can't write there even
by mistake. Creating that role means granting read permission on the clinical tables, which changes the clinical
schema's permissions. That is the DBA's decision, not ours (constraint 2: we never touch `clinical`), so it is
written down for the DBA instead of being run:

- **File:** [`dba_readonly_role.sql`](dba_readonly_role.sql). It creates `clinical_reader` (SELECT on clinical,
  nothing else) and the login `reporting_refresh` (a member of it, owner of the `reporting` schema), then lists the
  permissions so the DBA can check they are SELECT only.
- **Run by the DBA**, once per database: `psql -d healthtech -f reporting/refresh/dba_readonly_role.sql`, then
  `\password reporting_refresh` in psql, which prompts for the password. The password is the DBA's to choose; it is
  never written in the repository, a file or the command line.
- **Then** point the refresh's connection at `reporting_refresh`.

Until then (as in this lab) the refresh runs as the database owner, and only the code's discipline (every clinical
access is a SELECT, checked by the 8 tables / 8 indexes count in `reporting/checks/clinical_untouched.sql`, run after each build) keeps it read-only.

## When something goes wrong

The refresh log is the first place to look:

```sql
-- What: the last ten runs: type, window, data as of, result, how much was reloaded, how long it took.
-- Why:  shows at a glance whether last night's run succeeded and what it did.
SELECT run_id, run_type, as_of, window_start, data_through, status, patients_reloaded, visits_reloaded,
       finished_at - started_at AS duration, message
FROM reporting.refresh_log
ORDER BY run_id DESC
LIMIT 10;
```

| What you see | What it means | What to do |
| --- | --- | --- |
| `status = failed` | The run hit an error and **rolled back**: nothing changed, the reports still show the previous day | Read the error at the end of `logs/refresh.log` (it names the file and line). Fix the cause (often a bad source row: ask the clinical system's owners). Run the same command again. |
| `REFRESH SKIPPED` in the log | Another run (or a build) held the lock; this one stopped and changed nothing | Wait for the other run to finish (`status` changes from `running`), then run again if needed. |
| A row stuck at `status = running`, no refresh process running | The process was killed (e.g. a server restart); it rolled back, nothing changed | Run the refresh again. The next run marks the stuck row `failed` before it starts, then refreshes normally. |
| Nights were missed (no `success` for several days) | Late data from those days hasn't arrived | Run once with a wider window: `reporting/refresh/refresh.sh healthtech nightly --days 45` (31 + days missed), or the weekly full reload. |
| The numbers look wrong, or a correction to an old visit isn't showing | The nightly can't see corrections to visits older than 31 days | Run `reporting/refresh/refresh.sh healthtech weekly_full`. |
| Need to check the whole layer | — | `DB=healthtech ./scripts/psql.sh reporting/checks/verify_all.sql`: every row must say PASS (on a copy that is not a whole multiple of the sample, the 13 checks that compare with `clinical` itself). It stops with an error if any check fails. |

Every command can be run again safely: a second run on the same data gives exactly the same result (tested:
`reporting/results/refresh_tests.txt`).

**Never** run `reporting/build_all.sql` on a database that is already live: it rebuilds from scratch and loses the
provider history and the refresh log built up since (ADR 0004, ADR 0005). It is only for setting up a new database.
