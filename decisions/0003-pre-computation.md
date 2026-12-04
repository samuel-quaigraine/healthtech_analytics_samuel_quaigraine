# ADR 0003: What is pre-computed and why

- Status: **accepted** (decided in phase 14, after the reporting layer was built and the four questions were timed
  on it at 4× and 12×; it was "proposed" until then, as the work plan required)
- Date: 2026-12-04
- Answers: the baseline timings, the reporting-layer timings (`benchmarks/results.md`), the indexing experiment
  (`experiments/indexing/README.md`), RDM-19
- Related: ADR 0001 (grain), ADR 0002 (bridges), ADR 0005 (refresh), ADR 0006 (readmission rule)

## Context

"Pre-computing" means working out part of an answer ahead of time, during the nightly refresh, and storing it, so
the question only has to read the stored result. It makes answers fast, but every stored result is one more thing
the refresh must rebuild and one more place where numbers could drift from the detail. So this ADR was left open
until the reporting layer existed: what to pre-compute depends on **which questions miss the 2-second budget on the
reporting layer itself**, not on the clinical schema. **4× is the scale-up script's default; 12× is three times that
default** (554,752 and 1,664,256 visits).

### On the clinical schema, the questions were far over budget

Warm median of 5 runs (`benchmarks/results.md`): 3.5–7.6 s at 4×, 12.4–72.3 s at 12×. Every question reads the
whole history every time; its sorts and hash tables exceed the default 4 MB of working memory and spill to disk.

### Indexes don't help (`experiments/indexing/README.md`)

On a copy of the clinical schema with six indexes chosen from those plans, PostgreSQL used none of them in any of the
eight plans; forcing them made three of four runs slower (Q3 2.4× slower at 4×); they cost 65% more storage and made
every write 2.1–2.5 times slower. An index finds a few rows fast; these questions need all of them.

### The star schema alone isn't enough either

The four questions were written against the fact table and bridges (`reporting/queries/from_fact/`) and timed with
the same harness:

| Question | 4× | 12× | Within 2 s at 12×? |
| --- | --- | --- | --- |
| Q1 Specialty workload | 3,327.3 ms | 16,434.3 ms | no |
| Q2 Conditions and treatments | 4,214.3 ms | 14,445.7 ms | no |
| Q3 Readmissions | 1,806.1 ms | 5,505.7 ms | no |
| Q4 Revenue | 1,002.1 ms | 2,916.9 ms | no |

The cleaning and the narrower tables helped (Q2 went from 72 s to 14 s at 12×), but the work each question does is
inherently whole-history: **Q1** must sort every visit to count distinct patients per month (12 of its 16.5 s, on
disk); **Q2** must join both bridges in full to count visits with each code; **Q3** must sort every visit by patient
to find each one's next visit; **Q4** must read the whole 293 MB fact table. No table layout or index removes that
work; it can only be done less often.

## Decision

**Pre-compute all four questions.** Following the decision rules this ADR set in advance (pre-compute a question
only if it misses 2 s at 12×; pick the smallest candidate; rebuild it inside the refresh; reconcile it with the
detail), each question gets the candidate it was matched with:

| | Table | One row is | Rows at 12× | Q |
| --- | --- | --- | --- | --- |
| C1 | `agg_monthly_workload` | one specialty at the time × visit type × admission month: visits, distinct people, empty visits | 864 | Q1 |
| C2 | `agg_condition_treatment_pairs` | one condition × procedure: visits together, visits with each side, the base of the lift formula | 300 | Q2 |
| C3 | `readmission_index_stay` | one closed, documented inpatient or emergency stay: its next visit already found, one yes/no column per hole of the definition | 682,128 | Q3 |
| C4 | `agg_monthly_revenue` | one specialty at the time × admission month: visits billed, bills, charged, collected | 288 | Q4 |

How (`reporting/ddl/12_aggregates.sql`, `reporting/load/07_refresh_aggregates.sql`):

- **Plain tables, rebuilt whole by every refresh** (build, nightly and weekly), in the **same transaction** as the
  fact and bridges, after them. Readers never see a summary out of step with the detail: both change at COMMIT.
  Materialized views were not needed: a plain `DELETE` + `INSERT … SELECT` in the run's transaction does the same,
  in readable SQL, under the refresh's existing lock.
- **C3 stays at stay level, not as a finished rate.** Keeping one yes/no column per hole means the headline, the
  death-rule variant (RDM-19) and the two choices left to Dr. Mensah in ADR 0006 (emergency stays as index stays;
  outpatient returns) are filters on C3, not new calculations. That is why it is the only large one.
- **Proof that nothing changed:** the four live queries (`reporting/queries/`) and the versions computed straight
  from the fact (`reporting/queries/from_fact/`) give **byte-identical answers** at 1×, 4× and 12×
  (`reporting/results/<scale>/`), and five reconciliation checks compare each table's totals with the detail on
  every verification (`reporting/checks/06_aggregates.sql`, V-39..V-43, all PASS).

### Result

| Question | 4× | 12× | Within 2 s? |
| --- | --- | --- | --- |
| Q1 Specialty workload | 4.2 ms | 4.7 ms | yes |
| Q2 Conditions and treatments | 1.7 ms | 2.5 ms | yes |
| Q3 Readmissions | 67.8 ms | 348.8 ms | yes |
| Q4 Revenue | 12.9 ms | 86.3 ms | yes |

Warm medians; cold runs and plans in `benchmarks/results/reporting/` and `benchmarks/results.md`.

## Alternatives considered

| Alternative | Status | Evidence |
| --- | --- | --- |
| **C0: nothing pre-computed** (questions on the star schema) | **rejected after measuring**: all four miss 2 s at 12× (2.9–16.4 s) | `benchmarks/results/reporting/12x/q*_from_fact_timings.txt` |
| Indexes on the clinical schema | **rejected**: unused by the planner, slower when forced, writes 2.1–2.5× slower, and forbidden by the constraint never to touch `clinical` | `experiments/indexing/README.md` |
| Indexes on the reporting tables | **not chosen**: the slow part is sorting or reading everything, not finding a few rows; the indexing experiment showed the planner ignores indexes for whole-table work | `experiments/indexing/README.md` |
| Tuning memory (`work_mem`) so sorts stay in memory | **rejected**: the server must run on default settings (1 CPU, 1 GB RAM, no `postgresql.conf` tuning) | CLAUDE.md constraint 6 |
| Materialized views (`REFRESH MATERIALIZED VIEW CONCURRENTLY`) | **not chosen**: plain tables rebuilt in the refresh transaction give the same result, stay in step with the detail by construction, and need no extra unique indexes | ADR 0005 |
| Storing Q3 as a finished rate per specialty | **rejected**: each definition choice (death rules, emergency stays, outpatient returns) would need a new table; C3's yes/no columns serve them all | ADR 0006, RDM-19 |
| A different product (MongoDB, a cache) | **out of scope this year** ("no new products"); see the NoSQL memo | `memos/nosql_memo.md` |

## Consequences

- Every question now answers in well under 2 seconds at 12×; the slowest (Q3) in about a third of a second.
- The heavy work moves to the night. Rebuilding the four tables makes the nightly refresh 2 min 12 s → 3 min 26 s and
  the weekly reload 6 min 43 s → 9 min 47 s at 12× (`reporting/refresh/SCHEDULE.md`): both still fit easily.
- The answers are as fresh as the last refresh, which was already true of the whole reporting layer (ADR 0005).
- Four more tables to keep in step with the detail, each with a reconciliation check (V-39..V-43) and a version of its
  question that computes the same answer from the detail, for anyone who wants to check it.

## What this cannot do

- Make a **new** question fast: a new breakdown (by hospital, by age group, by payer) reads the star schema directly,
  at star-schema speed (seconds at 12×), or needs its own pre-computed table.
- Add **distinct patients across months**: C1's distinct patients are per month; a patient seen in two months counts
  in both, so they can't be summed into a yearly figure (a yearly count needs the fact table).
- Show **today's** data: only data as of the last refresh.
