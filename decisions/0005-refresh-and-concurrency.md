# ADR 0005: Refresh schedule, idempotence and concurrency

- Status: accepted (the run times are measured when the refresh is built, phase 4)
- Date: 2026-12-03
- Answers: REL-15, REL-16, REL-07, REL-14, BIL-11, ENC-07, ENC-08, PHX-03
- Related: ADR 0001 (what is loaded), ADR 0003 (what else the refresh may rebuild), ADR 0004 (the nightly change
  check)

## Context

The reporting layer is a copy of the clinical data, cleaned and reshaped. A copy goes stale, so it must be
refreshed on a **documented schedule** that someone other than its author can run and repair (the brief). The
constraints:

- **The clinical schema is read, never changed** (no indexes, no triggers, no extra columns). Every read of a
  clinical table is therefore a full read of that table; reading all 554,752 visits at 4× took 112 ms in the
  baseline Q1 plan (`benchmarks/results.md`), but the joins and sorts on top of it are what made the baseline slow.
- **The DBA blocks analyst load in business hours**, because the clinical database serves bedside systems.
- **Nothing in the clinical tables says when a row last changed**: there is no "updated at" column on any table
  (`source/schema.sql`). The refresh can't ask "what changed since yesterday?"; it has to reload a time window.
- **Default settings, modest hardware** (1 CPU, 1 GB RAM): no replication, no configuration changes.

How late does data arrive? (`findings/relationships/`)

- Diagnoses and bills arrive with the visit: no diagnosis is dated after its visit's admission day (REL-16), and
  every bill is dated on it (BIL-11).
- **Discharges and procedures arrive later: up to 25 days after admission**; 99% of procedures within 9 days and 99%
  of discharges within 14 (REL-15).
- Empty visits are spread over all 24 months, so they are not data still to arrive (REL-07, REL-14).
- 565 visits are open (no discharge date): 253 admitted in the last month and still in hospital, 312 never closed
  (ENC-07, ENC-08). An open visit can be closed at any time.

## Decision

### Schedule and freshness

| Job | When | What it reloads |
| --- | --- | --- |
| **Nightly refresh** | every night at 02:00, outside business hours | the provider change check (ADR 0004), then every visit **admitted in the last 31 days** plus every visit **still open** (in the reporting layer or in clinical), with their diagnoses, procedures and bills, then everything derived from them |
| **Weekly full rebuild** | Sunday 03:00 | everything, from the whole clinical history: the safety net for corrections to older visits, which the nightly window can't see because nothing records when a row changed |

- **31 days** = the 25-day maximum delay seen in the extract (REL-15) plus a margin of 6 days, so a slow discharge
  or procedure is still picked up even if a night is missed.
- **Freshness promise for meetings:** the reports show the data **as of the end of the previous day**. Every run
  writes a line to `reporting.refresh_log` (start, end, window, rows per table, success or failure), and every report
  shows "data as of" from the last successful run.
- **Derived values that depend on other visits** are recomputed for **every patient who has a visit in the window**,
  not only for the window's visits: a new visit can turn a stay discharged weeks ago into a readmission (ADR 0006),
  a new duplicate patient copy needs merging (ADR 0001), and a new "expired" visit changes the after-death flags of
  that patient's later visits.
- The scheduler is the host's `cron` calling one script (`reporting/refresh/refresh.sh`, through `docker compose`),
  so no new product is introduced. The run times at 4× and 12× are measured when the refresh is built (phase 4);
  if the weekly rebuild is too slow for its slot, it moves to a monthly slot and that change is recorded here.

### Idempotence: running it twice gives the same result

"Idempotent" means a run can be repeated safely: the second run leaves the data exactly as the first did.

- **Facts and bridges: delete the window, then re-insert it**, inside one transaction. Re-running the same night
  deletes and re-inserts the same rows. Visits deleted from clinical inside the window disappear from reporting too.
- **Provider dimension:** the change check only acts where the open row differs from `clinical.providers`
  (`IS DISTINCT FROM`); a second run finds no difference and does nothing (ADR 0004).
- **Lookup dimensions** (specialties, departments, diagnosis and procedure codes): `INSERT … ON CONFLICT DO UPDATE`
  (insert new rows, update changed ones), which is safe to repeat.
- Pre-computed tables, if ADR 0003 chooses any, are rebuilt in the same transaction from the reloaded detail.

### Concurrency: nobody waits, nothing collides

| Risk | Safeguard |
| --- | --- |
| Two refreshes running at once (cron plus a manual run) | the script first takes a **PostgreSQL advisory lock** (`pg_try_advisory_lock`: a named lock any session can claim); if another run holds it, the second run stops at once with a message instead of colliding |
| A refresh reading clinical tables while the bedside system writes | the refresh transaction runs at `REPEATABLE READ`: every clinical table is read as of the same moment, so a visit is never loaded without the bills written a second later. It only reads, so it never blocks a clinical write |
| Readers seeing a half-finished refresh | delete and insert happen in **one transaction**. PostgreSQL keeps the old rows visible to readers until the commit (each reader sees a consistent snapshot); at commit the new data appears all at once. The refresh never uses `TRUNCATE`, which would lock readers out for the whole reload |
| Two scripts locking the same tables in a different order (a deadlock: each waits for the other) | every script touches tables in the **same order**: dimensions, then the fact, then the bridges, then derived and pre-computed tables |
| A dashboard showing panels from different moments | multi-panel reports run their queries in one `REPEATABLE READ` transaction, so all panels match one snapshot |
| The refresh accidentally changing clinical data | the refresh runs as a database role that has **only `SELECT`** on the `clinical` schema; it can't write there even by mistake |

After each commit the script runs `ANALYZE` on the reloaded tables so the planner's statistics stay current.

### Recovery steps (for whoever is on duty)

1. **A run failed:** nothing was changed (the transaction rolled back). Read the error in `refresh_log`, fix the
   cause, run the same command again.
2. **Nights were missed:** run the refresh with a window starting at the last successful run minus 31 days (the
   script takes the number of days as an option), or run the full rebuild.
3. **The numbers look wrong:** run the full rebuild; it rebuilds everything from clinical and is idempotent too.
4. **"Refresh already running":** another run holds the advisory lock; wait for it, check `refresh_log`.

## Alternatives considered

| Alternative | Why rejected | Evidence |
| --- | --- | --- |
| **Full reload every night** | Simplest and always correct, but reads and reshapes the whole history every night; its run time at 12× is unknown yet. Kept as the weekly safety net | phase 4 timings |
| **Load only rows changed since the last run** (a "watermark") | Nothing in the clinical tables records when a row changed | `source/schema.sql` |
| **Change data capture / logical replication** (streaming every change) | Needs `wal_level = logical` in `postgresql.conf` and a publication on the clinical tables: a configuration change and an object on clinical, both forbidden | constraints 2 and 6 |
| **Triggers on the clinical tables** to log changes | Changes the clinical schema and adds work to every bedside write | constraint 2; the indexing experiment shows what extra work per insert costs (six indexes made writes 2.1–2.5× slower) |
| **A 14-day window** | Misses the late discharges and procedures between 15 and 25 days after admission (about 1% of each) | REL-15 |
| **Refreshing during business hours** | Puts analytical load on the clinical server when bedside systems need it; the reason analysts were blocked | brief |
| **`TRUNCATE` and reload** | `TRUNCATE` takes the strongest table lock: reports would wait for the whole reload | PostgreSQL 16 docs, 13.3 Explicit Locking |
| **`pg_cron` or an external scheduler** | A new extension or product; the host's `cron` already exists | "no new products this year" |

## Consequences

- During meetings the reports are at most one day old, and they say so.
- The nightly run reads every clinical table once (no index may be added), but only reshapes 31 days plus open
  visits, at night.
- The 312 never-closed visits (ENC-08) are reloaded every night, forever; that is a few hundred rows.
- Every rule is in a short SQL file run by one script, with a log anyone can read: no black box.

## What this cannot do

- **Real-time reporting:** today's visits appear tomorrow.
- **See corrections to visits older than 31 days** until the next weekly rebuild, because the source doesn't record
  when a row changed.
- **Date a provider move more precisely than the night it is seen** (ADR 0004).
- **Guarantee run times** before they are measured at 4× and 12× in phase 4.
