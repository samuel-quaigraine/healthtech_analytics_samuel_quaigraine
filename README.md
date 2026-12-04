# HealthTech Analytics: reporting layer

A separate PostgreSQL 16 reporting layer for HealthTech's clinical system.
The clinical schema is never modified.

**Start here:** the one-page memo to Dr. Mensah, [`memos/executive_memo.md`](memos/executive_memo.md). Then the
diagnosis ([`memos/findings_memo.md`](memos/findings_memo.md)), the design ([`erd/reporting_erd.md`](erd/reporting_erd.md),
[`decisions/`](decisions/README.md)), the reporting layer ([`reporting/README.md`](reporting/README.md)), the timings
([`benchmarks/results.md`](benchmarks/results.md)) and the trust monitor ([`improvement/README.md`](improvement/README.md)).

**4× is the scale-up script's default; 12× is three times that default** (554,752 and 1,664,256 visits; the
delivered sample, 1×, has 138,688).

## Layout

| Folder | What it holds | Deliverable |
| --- | --- | --- |
| source/ | The clinical extract as received: schema.sql, load.sql, data/*.csv | input |
| scripts/ | scale_up.py and helper scripts | setup |
| findings/ | Data diagnosis: profile, checks and findings per table, then per topic (relationships, readmission, provider history, specialty attribution, scaled data) | 1 |
| baseline/ | The four questions run against the clinical schema as-is, with timings | 1 |
| experiments/indexing/ | Indexes on a copy of clinical (clinical_indexed) and their timings | 1, 3 |
| reporting/ | Star schema DDL, load, nightly/weekly refresh, the four questions (pre-computed), checks and results | 2 |
| erd/ | ERD of the source schema and of the reporting schema (draw.io and Markdown), refresh flow | 2 |
| benchmarks/ | Shared timing harness and recorded results at 4× and 12× (baseline, indexed copy, reporting layer) | 1, 2 |
| decisions/ | Architecture Decision Records (ADRs) | 3 |
| memos/ | Findings memo, NoSQL memo, executive memo | 1, 3, 4 |
| improvement/ | The improvement beyond the brief | 5 |

## Quick start

Prerequisites: Docker Desktop running, and a bash shell (Git Bash on Windows).

1. Create your environment file and set a password:

   ```bash
   cp .env.example .env
   # edit .env and set POSTGRES_PASSWORD
   ```

2. Start PostgreSQL 16 and load the clinical extract (re-runnable). The script
   checks the row count of each of the 8 tables:

   ```bash
   ./scripts/load_extract.sh
   ```

3. Run SQL inside the container. With no argument it opens an interactive psql; with a file it runs it
   (any .sql file in the repo; the repo is mounted read-only at /work in the container):

   ```bash
   ./scripts/psql.sh
   ./scripts/psql.sh findings/encounters/encounters_checks.sql
   ```

   Plain psql also works: `docker compose exec db psql -U <user> -d <db>` (user and database from .env).

4. Reset: stop the container and delete its data volume (asks first):

   ```bash
   ./scripts/reset_db.sh
   ```

## Reproduce the whole project

All commands from the repository root, in Git Bash. Each step is safe to re-run.

```bash
# 1. the three databases: the delivered sample (1x) and the two scaled sizes
python scripts/scale_up.py --factor 4 && python scripts/scale_up.py --factor 12
for s in 1 4 12; do ./scripts/load_extract.sh --scale $s; done

# 2. the diagnosis: every check, every table and topic (findings/)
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

# 6. "can today's numbers be trusted?"
improvement/monitor/monitor.sh healthtech_12x

# 7. the tests: refresh (13 checks) and trust monitor (14 checks), on throwaway copies of healthtech_1x
reporting/refresh/tests/run_refresh_tests.sh
improvement/monitor/tests/run_monitor_tests.sh
```

