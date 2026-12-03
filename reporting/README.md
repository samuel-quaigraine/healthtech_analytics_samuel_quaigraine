# Reporting layer

The star schema designed in ADRs 0001–0006 ([`erd/reporting_erd.md`](../erd/reporting_erd.md),
[`erd/reporting_erd.drawio`](../erd/reporting_erd.drawio)), built in schema `reporting` on the same PostgreSQL 16
server. It **reads** `clinical` and never writes to it: after every build `clinical` still has exactly its 8 tables
and 8 primary-key indexes.

**4× is the scale-up script's default; 12× is three times that default** (554,752 and 1,664,256 visits).

## Build and check it

```bash
DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql                                       # build (or _4x, _12x)
DB=healthtech_1x ./scripts/psql.sh reporting/checks/verify_all.sql > reporting/results/1x/verify_load.txt   # check
```

`build_all.sql` drops and recreates the `reporting` schema and loads it, in **one transaction**: if any step fails,
nothing is kept. Running it again gives the same result. (The nightly refresh, next phase, reloads in place instead
so readers never wait; see ADR 0005.)

## What runs, in order

| Step | File | What it does | Rules / findings |
| --- | --- | --- | --- |
| 1 | `ddl/01_schema.sql` | empty `reporting` schema | constraint 1 |
| 2 | `ddl/02_audit_tables.sql` | `refresh_log`, `quality_log`, `patient_merge_log` | ADR 0001, 0005 |
| 3 | `ddl/03`–`09` | the seven dimensions | ADR 0001, 0002, 0004 |
| 4 | `ddl/10_fact_encounter.sql` | the fact table: one row per visit | ADR 0001 |
| 5 | `ddl/11_bridges.sql` | visit ↔ diagnosis and visit ↔ procedure, primary keys against double counting | ADR 0002 |
| 6 | `ddl/12_aggregates.sql`, `ddl/13_indexes.sql` | intentionally empty until the four questions are timed (ADR 0003, proposed) | ADR 0003 |
| 7 | `load/00_start_run.sql` | opens a `refresh_log` row; every loaded row points at it | ADR 0005 |
| 8 | `load/01_load_lookups.sql` | dates, specialties, departments (+ "Not recorded"), 20 conditions with the ICD-10 dot restored, 15 procedures | R-02, R-12, DIA-01..03 |
| 9 | `load/02_backfill_provider_history.sql` | Type 2 provider history: move dates re-derived from the visits, 666 rows | ADR 0004, PHX-01..13 |
| 10 | `load/03_load_dim_patient.sql` | one row per person: 424 copies merged and logged, sex mapped, impossible birth dates blanked | R-01, R-04..R-07, PAT-01, PAT-02 |
| 11 | `load/04_load_fact_encounter.sql` | every visit except the 261 empty copies, with the specialty at the time, charged and collected, and 10 quality flags | R-08..R-17, R-24..R-27, SPA-10 |
| 12 | `load/05_load_bridges.sql` | diagnoses (2,100 copies dropped) and procedures on each visit, implausible codes flagged | R-02, R-19, R-21, R-29 |
| 13 | `load/06_finish_run.sql` | marks the run successful, refreshes planner statistics | ADR 0005 |

Every row a rule removes or changes is written to `quality_log` with its rule (R-xx, from
[`cleaning_rules.md`](../findings/field_reliability/cleaning_rules.md)) and finding ID; nothing is deleted silently.

## Verification: 38 checks, all PASS at 1×, 4× and 12×

`checks/verify_all.sql` runs one file per area and judges every check the same way (`checks/99_report.sql`):

| File | Checks | What it proves |
| --- | --- | --- |
| `checks/01_visits.sql` | V-01..V-11 | every clinical visit is in the fact or logged as an empty copy; each flag reproduces its finding (ENC-01, 02, 07, 10, 12, 14; REL-05, 06; SPA-10) |
| `checks/02_provider_history.sql` | V-12..V-21 | the backfill finds the same 29 movers and move dates as `findings/provider_history`; no overlapping periods; every visit uses the row valid on its date; visits per history basis reproduce the recoverable-vs-lost table |
| `checks/03_patients.sql` | V-22..V-26 | every clinical patient is a person or a logged copy (PAT-01, 02, 07..10) |
| `checks/04_codes.sql` | V-27..V-32 | 20 conditions, 15 procedures; every diagnosis and procedure linked or logged (DIA-01, 04, 05; PRC-02, 03) |
| `checks/05_money.sql` | V-33..V-38 | charged and collected reconcile with `clinical.billing` **to the cent** once copies, bills for missing visits and sign fixes are counted (BIL-01, 03, 04) |

Expected values are the 1× findings. At 4× and 12× they are multiplied by the scale, because `scale_up.py` copies
every patient, visit and child row N times (SCL-10); providers and codes are not copied, so those checks keep the
1× value. Results: [`results/1x/verify_load.txt`](results/1x/verify_load.txt),
[`results/4x/verify_load.txt`](results/4x/verify_load.txt), [`results/12x/verify_load.txt`](results/12x/verify_load.txt).

Two numbers in the findings were corrected while building this: impossible birth dates are **1,715 patients**, not
1,743 (the three checks PAT-07..09 overlap by 28); see `findings/patients/README.md`.

## Size and build time

On the lab's container (1 CPU, 1 GB RAM, default settings). Build time = the whole `build_all.sql`, wall clock.

| Scale | Visits in clinical | Fact rows | Diagnosis links | Procedure links | People | Reporting size | Build time |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1× | 138,688 | 138,427 | 253,512 | 126,377 | 40,096 | 58 MB | 18.8 s |
| 4× | 554,752 | 553,708 | 1,014,048 | 505,508 | 160,384 | 241 MB | 1 min 22 s |
| 12× | 1,664,256 | 1,661,124 | 3,042,144 | 1,516,524 | 481,152 | 721 MB | 5 min 10 s |

(Row counts from the build output and `pg_class`; people exclude the "Unknown patient" row. Outputs:
`results/<scale>/build_output.txt`.) The slowest step at 12× is the fact load (99 s), most of it checking each row
against its seven dimension keys.

## Still to come

| Phase | What | Files |
| --- | --- | --- |
| 13 | nightly refresh (31-day window + open visits), Type 2 change check, schedule, recovery steps | `refresh/` |
| 14 | the four questions against this schema, timed at 4× and 12×; ADR 0003 decided | `queries/`, `benchmarks/` |
