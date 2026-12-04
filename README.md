# HealthTech Analytics: a reporting layer for the clinical system

A separate, transparent **PostgreSQL 16 reporting layer** for HealthTech's clinical database. It answers leadership's
four questions in under half a second, refreshes itself every night, keeps where each doctor worked over time, and
checks every morning that its numbers can be trusted, **without ever changing the clinical system**.

> **Start here:** the one-page memo to the client, [`memos/executive_memo.md`](memos/executive_memo.md).

**Sizes used throughout: 4× is the scale-up script's default; 12× is three times that default** (554,752 and
1,664,256 visits; the delivered sample, 1×, has 138,688). 12× is about six years of 20% annual growth.

---

## Contents

1. [Results at a glance](#results-at-a-glance)
2. [The brief](#the-brief)
3. [Deliverables and where they are](#deliverables-and-where-they-are)
4. [Problems found and how they were solved](#problems-found-and-how-they-were-solved)
5. [Repository structure](#repository-structure)
6. [Getting started](#getting-started)
7. [Reproducing the whole project](#reproducing-the-whole-project)
8. [How the work was checked](#how-the-work-was-checked)
9. [Conventions](#conventions)
10. [Limits and open items](#limits-and-open-items)

---

## Results at a glance

| | Before (clinical database as delivered) | After (reporting layer) | Evidence |
| --- | --- | --- | --- |
| Q1 Specialty workload, 12× | 16.6 s | **4.7 ms** | [`benchmarks/results.md`](benchmarks/results.md) |
| Q2 Conditions and treatments, 12× | 72.3 s | **2.5 ms** | same |
| Q3 Readmissions, 12× | 17.4 s | **348.8 ms** | same |
| Q4 Revenue, 12× | 12.4 s | **86.3 ms** | same |
| Budget: under 2 s at 4× and 12× | missed by all four | **met by all four** | warm medians; cold runs and query plans in `benchmarks/results/` |
| Readmission rate | 25–30% read literally, nobody could compute it in under an hour | **21.65%** (20.39% if recorded deaths are trusted), in 0.35 s | [ADR 0006](decisions/0006-readmission-definition.md) |
| Where doctors worked in the past | current department only, overwritten on every move | tracked from now on; history rebuilt from July 2025 | [ADR 0004](decisions/0004-provider-department-history.md) |
| "Add indexes to the clinical database?" | the team was split | **No**: unused by the planner, writes 1.8–2.4× slower, +65% storage | [`experiments/indexing/README.md`](experiments/indexing/README.md) |
| "Move to MongoDB?" | the team was split | **No**: the questions cut across linked records | [`memos/nosql_memo.md`](memos/nosql_memo.md) |
| Checks | none | 43 verification checks, 13 refresh tests, 14 monitor tests: **all pass** | [How the work was checked](#how-the-work-was-checked), with links to each output |

---

## The brief

HealthTech's clinical system is a normalised PostgreSQL 16 database built for bedside work. Monthly reports slowed it
down so much that the DBA blocked analysts during business hours. Dr. Efua Mensah (Director of Clinical Informatics)
approved a separate reporting layer, on condition that the clinical database is never touched. A previous contractor's
unreadable stored procedures had been rejected, so everything must be understandable from diagrams and written
decisions. A readmission penalty starts next fiscal year.

**The four questions:**

| | Question |
| --- | --- |
| Q1 | How busy is each specialty, month by month? Visits and distinct patients by visit type. |
| Q2 | What conditions and treatments go together? Common diagnosis-procedure combinations. |
| Q3 | Which specialties keep readmitting patients? 30-day readmission rate, and the holes in its definition. |
| Q4 | Where does the money come from? Revenue by specialty by month. |

**Constraints:**
- PostgreSQL 16 only, no new products.
- Never modify the `clinical` schema.
- Track provider department history (Type 2), and state honestly how much past history is recoverable.
- Under 2 seconds per question at 4× and 12×.
- Modest hardware with default settings: 1 CPU, 1 GB RAM, no tuning.
- A documented refresh schedule.

---

## Deliverables and where they are

| # | Deliverable | Main files | What it contains |
| --- | --- | --- | --- |
| 1 | **Written diagnosis** with baseline timings | [`memos/findings_memo.md`](memos/findings_memo.md) · [`findings/`](findings/README.md) · [`baseline/`](baseline/README.md) · [`benchmarks/results.md`](benchmarks/results.md) | 34 problems ranked by risk, each with how it was found, its count and its impact on Q1–Q4; "looks wrong but isn't"; the four questions timed on the clinical schema as delivered; the indexing experiment |
| 2 | **Working reporting layer** | [`reporting/`](reporting/README.md) · [`erd/`](erd/reporting_erd.md) · [`reporting/refresh/SCHEDULE.md`](reporting/refresh/SCHEDULE.md) | ERDs of the source and the design (draw.io + Markdown); table definitions; load; nightly and weekly refresh; the four questions re-answered and re-timed; 43 verification checks |
| 3 | **Decision notes** (ADRs) and NoSQL memo | [`decisions/`](decisions/README.md) · [`memos/nosql_memo.md`](memos/nosql_memo.md) | six ADRs: grain, many-to-many, pre-computation, provider history, refresh, readmission definition; why the work stays relational and when to revisit |
| 4 | **One-page memo to Dr. Mensah** | [`memos/executive_memo.md`](memos/executive_memo.md) | results against her success criteria, findings, recommendations, what couldn't be verified, four decisions for her; no jargon |
| 5 | **Improvement beyond the brief** | [`improvement/`](improvement/README.md) | the trust monitor: every morning, "can today's numbers be trusted?" as GREEN / AMBER / RED, emailing only on a problem |

---

## Problems found and how they were solved

Each problem has a finding ID (see [Conventions](#conventions)). Counts are for the 1× sample; every rate is identical
at 4× and 12× (SCL-10).

### Performance and architecture

| Problem | Evidence | Solution | Where |
| --- | --- | --- | --- |
| Reports took 3.5–72 s and slowed bedside work | baseline timings and query plans: every question reads the whole history and spills to disk | a separate star schema, plus four small pre-computed tables rebuilt every night; questions now 2.5–349 ms at 12× | [`reporting/`](reporting/README.md), [ADR 0001](decisions/0001-fact-table-grain.md), [ADR 0003](decisions/0003-pre-computation.md) |
| "Just add indexes to the clinical database" | tested on a copy: the planner used none of six indexes; three of four questions got slower when forced; writes 1.8–2.4× slower | rejected, with evidence | [`experiments/indexing/`](experiments/indexing/README.md) |
| The star schema alone was still too slow | all four still missed 2 s at 12× (2.9–16.4 s): distinct counts and "next visit" need whole-history sorts | pre-compute each question (C1–C4), same transaction as the detail; answers proven byte-identical | [ADR 0003](decisions/0003-pre-computation.md), `reporting/queries/from_fact/` |
| "Move to MongoDB" | the questions cut across linked, many-to-many records; one server makes no CAP trade-off | rejected; document / key-value uses named; revisit triggers listed | [`memos/nosql_memo.md`](memos/nosql_memo.md) |

### Data problems that would have misled the reports

| Problem | Finding | Solution | Where |
| --- | --- | --- | --- |
| Each past visit's specialty is the doctor's **current** specialty (4,737 visits mislabelled) | PHX-13, SPA-10 | report the specialty **at the time**: the department from July 2025, else the doctor's history; 6,088 visits (4.4%) move | ADR 0001, `reporting/load/05_load_fact_encounter.sql` |
| Doctors' past departments were overwritten | PHX-01..12 | Type 2 provider table: 29 moves rebuilt from the visits, every period labelled recorded / inferred / assumed, nightly change check | ADR 0004, `reporting/load/02_backfill_provider_history.sql`, `reporting/refresh/provider_changes.sql` |
| Readmission definition full of holes (clinic visits, planned chemotherapy, copies, deaths, last 30 days…) | RDM-01..19 | one written rule (ADR 0006): 21.65%; Oncology falls from 39% to average | ADR 0006, `reporting/queries/q3_readmissions.sql` |
| The "expired" outcome is unreliable: 9,400 visits after a recorded death | ENC-12, ENC-21, ENC-24 | headline doesn't trust it; the rate with the death rules is always shown beside it | ADR 0006, RDM-19 |
| Payment status contradicts the money on 60% of bills | BIL-10, FLD-49 | revenue from amounts charged and collected, never the status | ADR 0001, `reporting/queries/q4_revenue.sql` |
| Duplicate bills (420), negative charges (141), bills for visits that don't exist (311, 636,177.56) | BIL-01, BIL-04, BIL-03 | copies dropped, signs corrected, missing-visit bills shown on their own line; totals reconcile to the cent | `reporting/checks/05_money.sql` (V-33..V-38) |
| 2,806 empty visits, 261 of them duplicate copies | REL-03, REL-05, ENC-11 | copies removed and logged; the rest kept and shown separately | ADR 0001 |
| 424 patients registered twice | PAT-01 | merged into the original, every merge logged | `reporting/load/03_load_dim_patient.sql` |
| ICD-10 codes with and without the dot: 17 conditions counted twice | DIA-01, DIA-02 | dot restored: 20 conditions, not 37 spellings | `reporting/load/01_load_lookups.sql` |
| Many-to-many diagnoses and procedures double-count visits; 2,100 copied diagnosis rows | DIA-04, DIA-05 | bridge tables with primary keys that make a double count impossible; counts are distinct visits | ADR 0002, `reporting/ddl/11_bridges.sql` |
| Conditions and treatments are paired no more often than chance, except one pair | FLD-46 | Q2 shows a "lift" (actual ÷ expected) next to every pair | ADR 0002, `reporting/queries/q2_conditions_treatments.sql` |
| Discharges and procedures arrive up to 25 days late; 565 visits still open | REL-15, ENC-07 | nightly reload of every patient touched in the last 31 days or still open | ADR 0005, `reporting/load/04_choose_scope.sql` |

The full ranked list (34 problems, plus 7 unreliable columns and what couldn't be verified) is in
[`memos/findings_memo.md`](memos/findings_memo.md). Every row a cleaning rule removes or changes is written to
`reporting.quality_log` with its rule (R-01..R-30, [`cleaning_rules.md`](findings/field_reliability/cleaning_rules.md))
and finding ID: nothing is deleted silently.

**Audit logs: retention and access.**
- `reporting.refresh_log` keeps every run for as long as the reporting layer exists; no refresh deletes from it.
- `reporting.quality_log` describes the data currently loaded. Each refresh replaces the entries for the rows it
  reloads, so every changed row has exactly one current entry.
- A first-time build (`reporting/build_all.sql`) recreates the schema, so both logs start afresh.
- No grant is made on the `reporting` schema, and PostgreSQL gives other roles no access to a new schema, so only
  the role that builds it and superusers can read the logs. Any wider access must be granted on purpose.
- The logs hold IDs, rule codes and the original value a rule changed. For rule R-06 that value is an impossible
  date of birth, so the logs stay inside the database and are never exported to the repository.

### Running it safely

| Problem | Solution | Where |
| --- | --- | --- |
| A refresh must not disturb readers, collide with another run, or half-finish | one transaction (delete + insert, never TRUNCATE), REPEATABLE READ, an advisory lock, failures logged and rolled back, stuck runs closed | [ADR 0005](decisions/0005-refresh-and-concurrency.md), [`reporting/refresh/`](reporting/refresh/refresh_flow.md) |
| The refresh should not be able to write to the clinical data | a read-only database role, prepared for the DBA to create | `reporting/refresh/dba_readonly_role.sql` |
| Nobody watches a 02:00 job: stale or broken numbers could reach a meeting | the trust monitor, 12 checks every morning, email only on a problem | [`improvement/`](improvement/README.md) |

---

## Repository structure

```text
.
├── README.md                       this file
├── docker-compose.yml              PostgreSQL 16.16, 1 CPU, 1 GB RAM, default settings
├── .env.example                    copy to .env and set the password (.env is gitignored)
│
├── source/                         the clinical extract exactly as received: never modified
│   ├── README.md                   what was delivered
│   ├── schema.sql                  the clinical tables
│   ├── load.sql                    loads the CSVs into them
│   └── data/                       the delivered CSVs (gitignored); scaled copies go to data/scaled/<N>x/
│
├── scripts/                        setup helpers
│   ├── load_extract.sh             create a database and load the extract (--scale 1 | 4 | 12)
│   ├── scale_up.py                 grow the sample N times, keeping its structure and defect rates
│   ├── compare_scaled.py           check the scaled data keeps every rate (findings/scaled_data)
│   ├── export_relationships.sh     CSV exports of relationship statistics
│   ├── psql.sh                     run a SQL file inside the container (DB=<database>)
│   └── reset_db.sh                 delete the database volume (asks first)
│
├── findings/                       the diagnosis
│   ├── README.md                   how the findings are organised
│   ├── run_all_checks.sh           run every profile and check file
│   ├── specialties/                one folder per table: profile, checks, findings (see findings/README.md)
│   ├── departments/
│   ├── providers/
│   ├── patients/
│   ├── encounters/
│   ├── diagnoses/
│   ├── procedures/
│   ├── billing/
│   ├── relationships/              links between tables, empty visits, late data; CSVs in exports/
│   ├── field_reliability/          can each column be trusted? cleaning rules R-01..R-30
│   ├── readmission/                16 holes in the definition, the waterfall, RDM-01..19
│   ├── provider_history/           how much past department history is recoverable (PHX-01..13)
│   ├── specialty_attribution/      which specialty a visit belongs to (SPA-01..10)
│   ├── scaled_data/                proof that 4× and 12× keep every defect rate (SCL-01..10)
│   └── output/                     saved output of every check
│
├── baseline/                       the four questions on clinical as delivered
│   ├── README.md                   what was run and what it shows
│   ├── queries/                    q1 to q4, one SQL file each
│   ├── results/                    the as-is answers at 4× and 12× (CSV)
│   └── export_answers.sh           save those answers
│
├── experiments/indexing/           "would indexes on clinical help?" (on copies only)
│
├── benchmarks/                     the shared timing harness and every timing
│   ├── README.md                   the measurement rules
│   ├── run_benchmark.sh            1 cold run + median of 5 warm runs, EXPLAIN (ANALYZE, BUFFERS)
│   ├── results.md                  baseline, indexed copy and reporting layer side by side, explained
│   └── results/                    per layer and scale: timings, query plans, timings.csv
│
├── erd/                            diagrams
│   ├── source_erd.drawio           the clinical schema, with each column's problems
│   ├── source_erd.md               the same diagram as text (Mermaid)
│   ├── reporting_erd.drawio        the star schema and the refresh flow
│   └── reporting_erd.md            the same diagrams as text (Mermaid)
│
├── reporting/                      the reporting layer (schema `reporting`)
│   ├── README.md                   how to build, refresh and check it; answers vs baseline
│   ├── build_all.sql               first-time build, one transaction (ONCE per database)
│   ├── ddl/                        13 table definitions: audit, 7 dimensions, fact, bridges, summaries
│   ├── load/                       9 load steps, from lookups to the pre-computed summaries
│   ├── refresh/                    nightly and weekly refresh, its schedule, flow and tests
│   ├── queries/                    the four questions (read the pre-computed tables); from_fact/ for comparison
│   ├── checks/                     43 verification checks, the clinical-untouched check, the Q3 reconciliation
│   ├── export_answers.sh           save the four answers as CSV
│   └── results/                    build, refresh and verification output and answers per scale; refresh tests
│
├── decisions/                      ADRs 0001–0006 and an index
│
├── memos/
│   ├── findings_memo.md            the diagnosis, ranked by risk
│   ├── nosql_memo.md               should HealthTech move to MongoDB?
│   └── executive_memo.md           the one-page memo to Dr. Mensah
│
└── improvement/                    the trust monitor
    ├── README.md                   the problem, the checks, how to use it, what it is worth
    ├── monitor/                    health_check.sql, monitor.sh and its tests
    └── results/                    test results and the monitor's output at 1×, 4×, 12×
```

---

## Getting started

Prerequisites: Docker running, and a bash shell. All commands run from the repository root.

- **Windows:** Docker Desktop and Git Bash. Python is `python`.
- **macOS/Linux:** Docker and the system bash. Python is usually `python3`: use it wherever the commands below say
  `python`.

The project was built and run with these versions:

| Tool | Version |
| --- | --- |
| PostgreSQL (image `postgres:16.16`) | 16.16 |
| Docker | 29.9.2 |
| Docker Compose | v5.6.1 |
| Python (scripts use the standard library only) | 3.15.2 |
| bash (Git Bash) | 5.3.15 |
| git | 2.56.0 |

1. Copy the eight delivered CSV files (`specialties.csv` … `billing.csv`) into `source/data/`. That folder is
   gitignored, so the extract never enters the repository.

2. Create your environment file and set a password:

   ```bash
   cp .env.example .env
   # edit .env and set POSTGRES_PASSWORD
   ```

3. Start PostgreSQL 16 and load the clinical extract (re-runnable; checks each of the 8 tables against its CSV):

   ```bash
   ./scripts/load_extract.sh              # or --scale 1 | 4 | 12 for healthtech_1x / _4x / _12x
   ```

4. Run SQL inside the container. With no argument it opens an interactive psql; with a file it runs it (the
   repository is mounted read-only at `/work` in the container):

   ```bash
   ./scripts/psql.sh
   DB=healthtech_1x ./scripts/psql.sh findings/encounters/encounters_checks.sql
   ```

5. Reset: stop the container and delete its data volume (asks first): `./scripts/reset_db.sh`

---

## Reproducing the whole project

Each step is safe to re-run. The scaled loads and the 12× build take several minutes each.

```bash
# 1. the three databases: the delivered sample (1x) and the two scaled sizes
python scripts/scale_up.py --factor 4 && python scripts/scale_up.py --factor 12
for s in 1 4 12; do ./scripts/load_extract.sh --scale $s; done

# 2. the diagnosis: every check, every table and topic
DB=healthtech_1x ./findings/run_all_checks.sh              # writes findings/output/

# 3. the baseline: the four questions on clinical as delivered, timed
benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q1_specialty_workload.sql q1    # and q2..q4, 12x

# 4. the reporting layer: build once, refresh, verify (43 checks must all PASS)
DB=healthtech_12x ./scripts/psql.sh reporting/build_all.sql
reporting/refresh/refresh.sh healthtech_12x nightly
DB=healthtech_12x ./scripts/psql.sh reporting/checks/verify_all.sql

# 5. the four questions on the reporting layer, timed, and their answers
benchmarks/run_benchmark.sh healthtech_12x reporting reporting/queries/q1_specialty_workload.sql q1  # and q2..q4
reporting/export_answers.sh
# (the two uncommitted plan files, see "Limits and open items", come from the from_fact version of Q2:
#  benchmarks/run_benchmark.sh healthtech_4x reporting reporting/queries/from_fact/q2_conditions_treatments.sql q2_from_fact
#  and the same with healthtech_12x)

# 6. "can today's numbers be trusted?"
improvement/monitor/monitor.sh healthtech_12x

# 7. the tests: refresh (13) and trust monitor (14), on throwaway copies of healthtech_1x
reporting/refresh/tests/run_refresh_tests.sh
improvement/monitor/tests/run_monitor_tests.sh
```

In production the refresh and the monitor run from cron; the exact lines are in
[`reporting/refresh/SCHEDULE.md`](reporting/refresh/SCHEDULE.md).

---

## How the work was checked

| Check | What it proves | Result |
| --- | --- | --- |
| **Verification** (`reporting/checks/verify_all.sql`, 43 checks) | every count matches the finding it comes from; every clinical visit, patient, diagnosis, procedure and unit of money is in the reporting layer or the quality log; money reconciles to the cent; the pre-computed tables match the detail | **43/43 PASS** at 1×, 4× and 12×: `reporting/results/<1x\|4x\|12x>/verify_load.txt` |
| **Identical answers** | the four fast queries give byte-identical answers to the same questions computed straight from the fact table | identical at 1×, 4× and 12×: `reporting/results/<scale>/q*.csv` against `reporting/results/<scale>/from_fact/` ([`benchmarks/results.md`](benchmarks/results.md)) |
| **Refresh tests** (`reporting/refresh/tests/`) | on a throwaway copy with a simulated night: new visit, doctor moves, late discharges, duplicate patient, bad record (fails and rolls back), re-run changes nothing, lock, stuck run, weekly catch-up | **13/13 pass**: [`reporting/results/refresh_tests.txt`](reporting/results/refresh_tests.txt) |
| **Monitor tests** (`improvement/monitor/tests/`) | each simulated problem turns its own check RED and the next refresh clears it | **14/14 pass**: [`improvement/results/monitor_tests.txt`](improvement/results/monitor_tests.txt) |
| **Clinical untouched** (`reporting/checks/clinical_untouched.sql`) | after the final build, `clinical` holds only what `source/schema.sql` creates: one primary key per table, no other index, constraint or trigger | **PASS** at 1×, 4× and 12×: `reporting/results/<scale>/clinical_untouched.txt` |
| **Measurement rules** | 1 cold run + median of 5 warm runs, real query output to `/dev/null`, no `count(*)` wrapper, no `LIMIT`, plans saved | [`benchmarks/README.md`](benchmarks/README.md) |

---

## Conventions

- **Finding IDs:** `<AREA>-<number>`, used everywhere (findings, memos, ADRs, SQL comments). SPE specialties ·
  DEP departments · PRO providers · PAT patients · ENC encounters · DIA diagnoses · PRC procedures · BIL billing ·
  REL relationships · RDM readmission · PHX provider history · SPA specialty attribution · SCL scaled data ·
  FLD field reliability. Verdicts: bug, real edge case, unclear, clean (and signal / contradiction / no signal for FLD).
- **Cleaning rules:** R-01..R-30 in [`findings/field_reliability/cleaning_rules.md`](findings/field_reliability/cleaning_rules.md).
- **SQL:** every file starts with a header (purpose, read-only or not, how to run it); every statement and CTE has a
  two-line *What / Why* comment in plain English. No stored procedures.
- **Read-only on clinical:** every file that touches `clinical` only SELECTs. Experiments that need changes run on
  copies (`clinical_indexed`) or throwaway databases (`healthtech_refresh_test`, `healthtech_monitor_test`).
- **Every number has a source:** a findings, results or benchmarks file, cited by ID or path.

---

## Limits and open items

- **History before July 2025** is partly lost: 37.5% of visits rest on the assumption that a doctor was where they
  are today (labelled `assumed` on every row). See ADR 0004.
- **The extract stops on 2026-08-31**, so the trust monitor correctly reports RED ("no new visits"); in production it
  would be GREEN on a normal morning.
- **Decisions for Dr. Mensah:** whether clinic follow-ups count as readmissions, whether emergency stays start the
  clock, the DBA's read-only role, and two questions for the clinical system's owners (end of the executive memo).
- **Two query-plan files are not committed:** `benchmarks/results/reporting/{4x,12x}/q2_from_fact_plan.txt` are held
  back because the repository's secret scan flags the ordinary plan text `Group Key: …diagnosis_key` (a false
  positive, to be cleared with DevSecOps). Their timings and explanation are committed.
- **Not tested:** MongoDB itself (new products are ruled out this year) and the live clinical write load.
