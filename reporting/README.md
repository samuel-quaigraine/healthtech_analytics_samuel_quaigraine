# Reporting layer

The star schema designed in ADRs 0001–0006 ([`erd/reporting_erd.md`](../erd/reporting_erd.md),
[`erd/reporting_erd.drawio`](../erd/reporting_erd.drawio)), built in schema `reporting` on the same PostgreSQL 16
server. It **reads** `clinical` and never writes to it: `checks/clinical_untouched.sql`, run after each build, shows
`clinical` still has exactly its 8 tables and 8 primary-key indexes (`results/<scale>/clinical_untouched.txt`).

**4× is the scale-up script's default; 12× is three times that default** (554,752 and 1,664,256 visits).

## Build, refresh and check it

```bash
DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql            # first build, ONCE per database (or _4x, _12x)
reporting/refresh/refresh.sh healthtech_1x nightly                    # every night (cron, 02:00)
reporting/refresh/refresh.sh healthtech_1x weekly_full                # every Sunday (cron, 03:00)
DB=healthtech_1x ./scripts/psql.sh reporting/checks/verify_all.sql > reporting/results/1x/verify_load.txt   # check
```

`build_all.sql` drops and recreates the `reporting` schema and loads it, in **one transaction**: if any step fails,
nothing is kept. It is for setting up a database; afterwards only the refresh runs, because a rebuild would throw
away the provider history and the refresh log built up since. The refresh reloads in place, so readers never wait:
[`refresh/SCHEDULE.md`](refresh/SCHEDULE.md) (when, how long, recovery) and
[`refresh/refresh_flow.md`](refresh/refresh_flow.md) (the steps, and how they were tested).

## What runs, in order

| Step | File | What it does | Rules / findings |
| --- | --- | --- | --- |
| 1 | `ddl/01_schema.sql` | empty `reporting` schema | constraint 1 |
| 2 | `ddl/02_audit_tables.sql` | `refresh_log`, `quality_log`, `patient_merge_log` | ADR 0001, 0005 |
| 3 | `ddl/03`–`09` | the seven dimensions | ADR 0001, 0002, 0004 |
| 4 | `ddl/10_fact_encounter.sql` | the fact table: one row per visit | ADR 0001 |
| 5 | `ddl/11_bridges.sql` | visit ↔ diagnosis and visit ↔ procedure, primary keys against double counting | ADR 0002 |
| 6 | `ddl/12_aggregates.sql`, `ddl/13_indexes.sql` | the four pre-computed tables C1–C4 the questions read; no extra indexes (none needed) | ADR 0003 |
| 7 | `load/00_start_run.sql` | opens a `refresh_log` row (run date, window, data as of); every loaded row points at it | ADR 0005 |
| 8 | `load/01_load_lookups.sql` | dates, specialties, departments (+ "Not recorded"), 20 conditions with the ICD-10 dot restored, 15 procedures | R-02, R-12, DIA-01..03 |
| 9 | `load/02_backfill_provider_history.sql` | Type 2 provider history: move dates re-derived from the visits, 666 rows | ADR 0004, PHX-01..13 |
| 10 | `load/03_load_dim_patient.sql` | one row per person: 424 copies merged and logged, sex mapped, impossible birth dates blanked | R-01, R-04..R-07, PAT-01, PAT-02 |
| 11 | `load/04_choose_scope.sql` | which patients' visits to (re)load: everyone on a build or weekly run, patients touched in the last 31 days on a nightly | ADR 0005, REL-15 |
| 12 | `load/05_load_fact_encounter.sql` | deletes the scope's old rows, then loads every visit except the 261 empty copies, with the specialty at the time, charged and collected, and 10 quality flags | R-08..R-17, R-24..R-27, SPA-10 |
| 13 | `load/06_load_bridges.sql` | diagnoses (2,100 copies dropped) and procedures on each visit, implausible codes flagged | R-02, R-19, R-21, R-29 |
| 14 | `load/07_refresh_aggregates.sql` | rebuilds C1–C4 from the fact and bridges, in the same transaction | ADR 0003 |
| 15 | `load/08_finish_run.sql` | marks the run successful, refreshes planner statistics | ADR 0005 |

The refresh (`refresh/refresh.sql`) runs steps 7, 8, 10–15 of the same files, with the provider change check
(`refresh/provider_changes.sql`) in place of the backfill (step 9); the load files are written so that running
them again is safe.

Every row a rule removes or changes is written to `quality_log` with its rule (R-xx, from
[`cleaning_rules.md`](../findings/field_reliability/cleaning_rules.md)) and finding ID; nothing is deleted silently.

## Verification: 43 checks, all PASS at 1×, 4× and 12× (after a build, a nightly and a weekly run)

`checks/verify_all.sql` runs one file per area and judges every check the same way (`checks/99_report.sql`):

| File | Checks | What it proves |
| --- | --- | --- |
| `checks/01_visits.sql` | V-01..V-11 | every clinical visit is in the fact or logged as an empty copy; each flag reproduces its finding (ENC-01, 02, 07, 10, 12, 14; REL-05, 06; SPA-10) |
| `checks/02_provider_history.sql` | V-12..V-21 | the backfill finds the same 29 movers and move dates as `findings/provider_history`; no overlapping periods; every visit uses the row valid on its date; visits per history basis reproduce the recoverable-vs-lost table |
| `checks/03_patients.sql` | V-22..V-26 | every clinical patient is a person or a logged copy (PAT-01, 02, 07..10) |
| `checks/04_codes.sql` | V-27..V-32 | 20 conditions, 15 procedures; every diagnosis and procedure linked or logged (DIA-01, 04, 05; PRC-02, 03) |
| `checks/05_money.sql` | V-33..V-38 | charged and collected reconcile with `clinical.billing` **to the cent** once copies, bills for missing visits and sign fixes are counted (BIL-01, 03, 04) |
| `checks/06_aggregates.sql` | V-39..V-43 | each pre-computed table's totals equal the detail it is built from (ADR 0003) |

Expected values are the 1× findings. At 4× and 12× they are multiplied by the scale, because `scale_up.py` copies
every patient, visit and child row N times (SCL-10); providers and codes are not copied, so those checks keep the
1× value. Thirteen checks compare with `clinical` or the reporting detail itself (kind `self`), so they are judged on any database, including
the refresh tests' copy with changed data. Results: [`results/1x/verify_load.txt`](results/1x/verify_load.txt),
[`results/4x/verify_load.txt`](results/4x/verify_load.txt), [`results/12x/verify_load.txt`](results/12x/verify_load.txt).

`checks/clinical_untouched.sql` confirms the clinical schema holds only what `source/schema.sql` creates: one
primary key per table, and no other index, constraint or trigger. It passes in all three databases:
`results/<1x|4x|12x>/clinical_untouched.txt`.

Two numbers in the findings were corrected while building this: impossible birth dates are **1,715 patients**, not
1,743 (the three checks PAT-07..09 overlap by 28); see `findings/patients/README.md`.

## Size and build time

On the lab's container (1 CPU, 1 GB RAM, default settings). Build time = the whole `build_all.sql`, wall clock.

| Scale | Visits in clinical | Fact rows | Diagnosis links | Procedure links | People | Build time | Reporting size* |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1× | 138,688 | 138,427 | 253,512 | 126,377 | 40,096 | 23.4 s | 144 MB (C1–C4: 16 MB) |
| 4× | 554,752 | 553,708 | 1,014,048 | 505,508 | 160,384 | 1 min 32 s | 519 MB (C1–C4: 42 MB) |
| 12× | 1,664,256 | 1,661,124 | 3,042,144 | 1,516,524 | 481,152 | 7 min 30 s | 1,554 MB (C1–C4: 125 MB) |

(Row counts from the build output; people exclude the "Unknown patient" row. Outputs:
`results/<scale>/build_output.txt`.) The slowest steps at 12× are the diagnosis bridge (2 min 17 s for
3,042,144 rows) and the fact load (2 min 10 s for 1,661,124 rows), most of it looking up each row's dimension keys.

\* Measured after a build, a nightly and a weekly run. Right after the first build (before C1–C4) the 12× schema
was 721 MB. The difference is mostly space left by deleted rows: the refresh deletes and re-inserts, and PostgreSQL
keeps the old rows until autovacuum (on by default) marks their space reusable, so later runs reuse it rather than
grow. That steady state is expected, not yet observed over weeks of nightly runs.

## The four questions

`queries/q1`–`q4` are the live queries: each reads a pre-computed table (ADR 0003) and is one statement, as the
benchmark harness requires. `queries/from_fact/` holds the same questions computed straight from the fact table and
bridges, kept so anyone can check the summaries: both give **byte-identical answers** at 1×, 4× and 12×
(`results/<scale>/q*.csv` against `results/<scale>/from_fact/q*.csv`; `export_answers.sh` exports both and stops
if any pair differs).

| Question | 12× clinical as delivered | 12× star schema | **12× pre-computed** |
| --- | --- | --- | --- |
| Q1 Specialty workload | 16.6 s | 16.4 s | **4.7 ms** |
| Q2 Conditions and treatments | 72.3 s | 14.4 s | **2.5 ms** |
| Q3 Readmissions | 17.4 s | 5.5 s | **348.8 ms** |
| Q4 Revenue | 12.4 s | 2.9 s | **86.3 ms** |

Warm medians; 4×, cold runs, plans and the explanation for a non-DBA: [`benchmarks/results.md`](../benchmarks/results.md).

### How the answers differ from the as-is baseline (4×, `baseline/results/4x/` vs `results/4x/`)

All differences are deliberate cleaning or definition choices; none is a calculation error:

| Question | As-is baseline | Reporting layer | Why |
| --- | --- | --- | --- |
| Q1 | 554,752 visits | 543,528 visits + 10,180 empty (553,708) | the 1,044 empty duplicate copies are removed (ENC-11); empty visits shown apart (REL-06); visits before a provider's move now count under the old specialty (SPA-10: Neurology +2,340, Pulmonology −1,520) |
| Q2 | 555 rows; breast cancer + chemotherapy 6,272 visits | 300 pairs; 6,476 visits, lift 1.729 | the undotted spellings are merged into one code (DIA-01); lift added (FLD-46) |
| Q3 | 25.04% (literal: every closed visit, any later visit in 30 days) | 21.65% without death rules, 20.39% with; every specialty 20.8–22.8% | the ADR 0006 rule closes the holes; Oncology falls from highest to average (planned returns, RDM-04); the small gap to RDM-19 is reconciled in `results/1x/q3_reconciliation.txt` |
| Q4 | 1,058,552,117.80 charged, 69.4% collected | 1,057,450,626.88 charged, 69.2% collected, + 2,544,710.24 on missing visits shown apart | duplicate bills removed (BIL-01), negative charges corrected (BIL-04), bills for missing visits on their own line (BIL-03); totals reconcile with `clinical.billing` (V-37, V-38) |

## Related

The one-page memo to Dr. Mensah is [`memos/executive_memo.md`](../memos/executive_memo.md). The trust monitor, which
checks every morning whether the reports can be trusted, is in [`improvement/`](../improvement/README.md).
