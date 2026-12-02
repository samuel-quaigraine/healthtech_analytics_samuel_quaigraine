# HealthTech Analytics: reporting layer

A separate PostgreSQL 16 reporting layer for HealthTech's clinical system.
The clinical schema is never modified.

## Layout

| Folder | What it holds | Deliverable |
| --- | --- | --- |
| source/ | The clinical extract as received: schema.sql, load.sql, data/*.csv | input |
| scripts/ | scale_up.py and helper scripts | setup |
| findings/ | Data quality checks and notes, one folder per table | 1 |
| baseline/ | The four questions run against the clinical schema as-is, with timings | 1 |
| reporting/ | Star schema DDL, load and refresh logic, rewritten questions | 2 |
| erd/ | ERD of the source schema and of the reporting schema | 2 |
| benchmarks/ | Shared timing harness and recorded results at 1x and 3x | 1, 2 |
| decisions/ | Architecture Decision Records (ADRs) | 3 |
| memos/ | Findings memo, NoSQL memo, executive memo | 1, 3, 4 |
| improvement/ | The improvement beyond the brief | 5 |

## Quick start

TODO: docker compose up, load the extract, scale it, build the reporting layer.

