# Refresh flow

**Diagram:** [`erd/reporting_erd.drawio`](../../erd/reporting_erd.drawio), page "Refresh flow". When it runs and how to
recover: [`SCHEDULE.md`](SCHEDULE.md). The reasoning: [ADR 0005](../../decisions/0005-refresh-and-concurrency.md).

One command, `reporting/refresh/refresh.sh <database> nightly|weekly_full`, runs
[`refresh.sql`](refresh.sql), which runs these steps in this order. Each step is a short SQL file with a What/Why
comment above every statement.

| # | Step | File | Why |
| --- | --- | --- | --- |
| 1 | Take the advisory lock (a named lock only our scripts use); if another run holds it, stop with `REFRESH SKIPPED` | `refresh.sql` | two runs must never collide |
| 2 | Write the run's row in `refresh_log`, **committed at once**: run date, window start, `data_through` (latest admission seen) | `../load/00_start_run.sql` | a failed run must still be on record |
| 3 | `BEGIN ISOLATION LEVEL REPEATABLE READ` | `refresh.sql` | every clinical table read as of the same moment; readers see nothing until COMMIT |
| 4 | Lookups: dates, specialties, departments, diagnosis and procedure codes (insert new, update changed) | `../load/01_load_lookups.sql` | dimensions first |
| 5 | Provider change check: changed department or specialty → close the open row, open a new one dated by the first visit in the new department (else the run date); add new providers | `provider_changes.sql` | Type 2 history, ADR 0004 |
| 6 | Patients: new people inserted, details updated, new duplicate copies merged and logged | `../load/03_load_dim_patient.sql` | one row per person, ADR 0001 |
| 7 | Choose the scope: **nightly** = every patient with a visit admitted in the last 31 days, still open, or in the window in reporting; **weekly_full** = every patient | `../load/04_choose_scope.sql` | late data arrives within 25 days (REL-15); whole patients, because a new visit changes older visits' flags |
| 8 | Delete the scope's log rows, bridge rows and visits; insert the visits again from clinical, cleaned and flagged | `../load/05_load_fact_encounter.sql` | delete + insert = the same result on a re-run |
| 9 | Insert the scope's diagnosis and procedure links | `../load/06_load_bridges.sql` | after the fact (they point at it) |
| 10 | Rebuild the four pre-computed tables C1–C4 from the fact and bridges | `../load/07_refresh_aggregates.sql` | the four questions read these (ADR 0003); same transaction, so never out of step |
| 11 | Mark the run `success` with patients and visits reloaded; refresh planner statistics | `../load/08_finish_run.sql` | "data as of" comes from successful runs only |
| 12 | `COMMIT`, release the lock | `refresh.sql` | readers see the new data all at once |

**If any step fails** the transaction rolls back: nothing changes and readers keep yesterday's data. `refresh.sh`
then runs [`mark_failed.sql`](mark_failed.sql), which marks the run `failed` (it takes the lock first, so it never
touches a run still in progress). Fix the cause and run the same command again.

**What the weekly run does not do:** rebuild the provider history or the refresh log. Only
[`../build_all.sql`](../build_all.sql) does that, once, when a database is first set up.

## How it was tested

[`tests/run_refresh_tests.sh`](tests/run_refresh_tests.sh) copies `healthtech_1x` to a throwaway database
(`healthtech_refresh_test`), changes the copy's data to simulate one night, and checks every step. The real
databases and `source/` are never changed. Result: [`../results/refresh_tests.txt`](../results/refresh_tests.txt),
**all tests passed**:

| Situation simulated | What had to happen | Test |
| --- | --- | --- |
| A diagnosis arrives with an impossible code | the refresh fails, rolls back (every table's fingerprint unchanged) and is logged `failed` | step 3 |
| The bad row is corrected | the same command succeeds | step 4 |
| A new inpatient visit with an undotted code and a negative charge | loaded; code linked as I63.9; charge 500.00 | T-01..T-03 |
| A provider moves to another department and specialty, and sees a patient there | old row closed the day before, new row from the first visit in the new department; the visit reported under the new specialty | T-04, T-05 |
| An August visit and an older visit, both open, are discharged; a late procedure arrives | both closed in reporting, the procedure linked (they were outside the window but open) | T-06, T-07 |
| A second copy of an existing patient is registered with a new visit | merged into the original; the visit counted under the original | T-08 |
| An old visit (2025) of an untouched patient is corrected | not seen by the nightly (known limit), seen by the weekly run | T-09 |
| The same nightly runs twice | every table's fingerprint unchanged | step 5 |
| A run was left `running` by a killed process | the next run marks it `failed`, then refreshes normally | step 5b |
| A refresh starts while another session holds the lock | stops with `REFRESH SKIPPED`, writes nothing | step 6 |
| After each successful run | every clinical visit, patient, diagnosis, procedure and amount of money is in reporting or in the quality log, and the pre-computed tables match the detail (the 13 reconciliation checks) | steps 4, 7 |

`tests/fingerprint.sql` prints one hash per reporting table (ignoring which run wrote each row); equal hashes
mean equal data.
