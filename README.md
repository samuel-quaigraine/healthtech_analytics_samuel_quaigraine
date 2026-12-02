# HealthTech Analytics: reporting layer

A separate PostgreSQL 16 reporting layer for HealthTech's clinical system.
The clinical schema is never modified.

## Layout

| Folder | What it holds | Deliverable |
| --- | --- | --- |
| source/ | The clinical extract as received: schema.sql, load.sql, data/*.csv | input |
| scripts/ | scale_up.py and helper scripts | setup |
| findings/ | Data diagnosis: profile, checks and findings per table, then per topic (relationships, readmission, provider history, specialty attribution, scaled data) | 1 |
| baseline/ | The four questions run against the clinical schema as-is, with timings | 1 |
| experiments/indexing/ | Indexes on a copy of clinical (clinical_indexed) and their timings | 1, 3 |
| reporting/ | Star schema DDL, load and refresh logic (with refresh flow diagram), rewritten questions | 2 |
| erd/ | ERD of the source schema and of the reporting schema | 2 |
| benchmarks/ | Shared timing harness and recorded results at 1x and 3x | 1, 2 |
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
   (files under findings/, baseline/, experiments/, reporting/, benchmarks/ or source/):

   ```bash
   ./scripts/psql.sh
   ./scripts/psql.sh findings/encounters/encounters_checks.sql
   ```

   Plain psql also works: `docker compose exec db psql -U <user> -d <db>` (user and database from .env).

4. Reset: stop the container and delete its data volume (asks first):

   ```bash
   ./scripts/reset_db.sh
   ```

