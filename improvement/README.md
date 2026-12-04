# Improvement beyond the brief: the trust monitor

**One command that answers, before anyone uses the numbers: "Can today's numbers be trusted?"**
GREEN, AMBER or RED, with the reason and what to do, for the reporting layer as a whole.

```bash
improvement/monitor/monitor.sh healthtech
```

## The problem it solves for Dr. Mensah's team

The reporting layer refreshes itself every night (`reporting/refresh/SCHEDULE.md`). That removes the hour of manual
work, but it creates a new risk: **numbers that look fine but aren't.** Nobody watches a 02:00 job. If it fails,
the reports quietly keep showing older data. If a hospital's feed stops, the refresh still "succeeds" and the
reports quietly stop at that day. If a source system starts sending broken records, the totals shift without anyone
noticing. Today the first person to find out would be an analyst, or Dr. Mensah herself, in a meeting, with the
numbers already on the screen.


## What it is worth, in her terms

- **No stale or broken numbers in a meeting.** A check after every refresh says whether today's figures can be
  used; if not, someone knows hours before the meeting, not during it.
- **Problems are found where they start.** A sudden jump in empty visits or visits after a recorded death, or a
  hospital going quiet, points straight at the source system to fix, the same kind of problem the diagnosis found
  by hand (REL-03, ENC-12) but now caught the morning it starts.
- **The readmission number is defensible.** Before the penalty year, every figure she quotes comes with "checked
  this morning: the reports match the detail" (the same reconciliation checks that prove the layer is complete).
- **Nobody has to watch it.** Run by cron with `--quiet`, it sends an email only when something is wrong, using the
  server's existing cron mail, so no new product is needed.

## What it checks

`improvement/monitor/health_check.sql` (read-only), one row per check, then an OVERALL row with the worst status:

| Check | GREEN when | Turns AMBER / RED when | Why it matters |
| --- | --- | --- | --- |
| M-01 Last refresh succeeded | the last finished run succeeded | RED: it failed | the reports still show the day before |
| M-02 No refresh stuck | no run "running" for over an hour | RED: one is (the longest measured run is under 10 minutes) | a killed run never finishes |
| M-03 Refreshed recently | last success 0–1 day ago | AMBER 2 days, RED 3 or more | nights were missed |
| M-04 New visits are still arriving | latest visit within a day of the run | AMBER 2–7 days, RED more | the refresh can succeed while the feed has stopped |
| M-05 Refresh time normal | within 1.5× its own median (last 7 runs of the same kind) | AMBER above 1.5×, RED above 3× | a refresh creeping towards the morning |
| M-06 Reports match the detail | all reconciliation checks pass | RED: any fails | fast but wrong numbers (reuses `reporting/checks/`, kind `self`) |
| M-07 Visit volume normal | 7 days before the run ≥ 75% of a usual week | AMBER below 75%, RED below 50% or no visits at all | part of the system stopped sending visits |
| M-08 – M-12 Data problems | rate in the last 31 days ≤ 1.5× the 91 days before | AMBER above 1.5×, RED above 2× (20 cases minimum) | a source started sending bad records: empty visits, visits after a recorded death, unknown providers, unknown patients, discharge before admission |

**Why these thresholds:** they come from what normal looks like in this data. Weekly volume is steady (the M-07
row of the normal morning in `results/monitor_tests.txt`: 1,305 visits against the usual week), so a drop is a real signal. Visits after a recorded death rise
naturally over time as deaths accumulate (ENC-12), so every data-problem rate is compared with the months
just before, never with all history. They are **starting values**, to be tuned with the team after a few weeks.

## How to use it

| Who | When | Command |
| --- | --- | --- |
| cron | every morning at 06:30, after the nightly refresh | `30 6 * * * cd /opt/healthtech && improvement/monitor/monitor.sh healthtech --quiet` (an email only on AMBER or RED) |
| an analyst | before preparing figures for a meeting | `improvement/monitor/monitor.sh healthtech` |
| anyone | to look at another day | `improvement/monitor/monitor.sh healthtech --now 2026-09-01` |

Exit code: 0 GREEN, 1 AMBER, 2 RED, 3 the check could not run. Every RED row says what to do; the recovery steps
are in `reporting/refresh/SCHEDULE.md`. It takes about 2 s at 1×, 7 s at 4× and 18 s at 12× (single
runs, indicative), mostly the reconciliation checks. Those checks read whole clinical tables, so run it on demand
outside business hours, or read the 6:30 result instead.

## Proof that it works

**Tested** (`improvement/monitor/tests/run_monitor_tests.sh`, result `results/monitor_tests.txt`: **14 of 14
pass**) on a throwaway copy of the 1× database, never on the real ones. A normal morning gives GREEN, and `--quiet`
prints nothing. Then one problem at a time, each turning its own check RED (exit 2). Where the "Cleared by" cell is
filled, the test also showed the next refresh clearing it; the others clear once their cause is fixed:

| Simulated | Check that fired | Cleared by |
| --- | --- | --- |
| two nights missed | M-03 | |
| last night's refresh failed | M-01 | the next successful refresh |
| a refresh "running" for two hours | M-02 | the next refresh (closes the stuck row) |
| a pre-computed table damaged | M-06 | the next refresh (rebuilds it) |
| a refresh three times slower than usual | M-05 | |
| 300 empty visits arriving in one week | M-08 | |
| two of the three hospitals stop sending visits for a week | M-07 (and M-06: deleting visits leaves quality-log entries behind, so V-31 fails, as ADR 0005 states) | |

Building the tests found two real flaws, both fixed:
- M-07 first counted "the last 7 days of data". If two hospitals stopped, the third hospital's visits kept the
  latest date current and the check stayed GREEN. It now counts back from the run date.
- With no visits at all for 13 weeks, "0 is at least 75% of 0" passed. It is now RED.

**On the real databases** (`results/health_1x.txt`, `health_4x.txt`, `health_12x.txt`) the monitor says **RED** at
every scale, correctly. The refreshes succeed and the reports match the detail (13 of 13), but the extract stops on
2026-08-31, so no new visits have arrived for 95 days (M-04) and none in the last week (M-07). In real use that is
precisely the situation it exists to catch: the job is green, the data is not.

## Limits

- It checks that the numbers are **complete, consistent and current**; it can't tell whether a correctly loaded
  visit is clinically right. The known data problems stay documented in `memos/findings_memo.md`.
- The thresholds are starting values from this extract; real traffic may need adjustment (weekends, holidays).
- The email relies on the server's cron mail being set up (standard on Linux servers; the DBA's call).
- It runs after the refresh, so it can say "don't trust this morning's numbers", not prevent the refresh from loading
  bad records; the refresh's cleaning rules already keep those out of the totals.

## Files

| File | What |
| --- | --- |
| `monitor/health_check.sql` | the checks (read-only) |
| `monitor/monitor.sh` | runs them, prints the table, sets the exit code, `--quiet` for cron |
| `monitor/tests/run_monitor_tests.sh`, `monitor/tests/scenario.sql` | the tests on a throwaway copy |
| `results/` | test results and the monitor's output on the 1×, 4× and 12× databases |
