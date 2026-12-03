# ADR 0003: What is pre-computed and why

- Status: **proposed** (to be decided after the reporting layer is built and re-timed, phase 5 of the work plan)
- Date: 2026-12-03
- Answers: the baseline timings (`benchmarks/results.md`), the indexing experiment
  (`experiments/indexing/README.md`), RDM-19
- Related: ADR 0001 (grain), ADR 0002 (bridges), ADR 0005 (refresh), ADR 0006 (readmission rule)

## Why this ADR is not decided yet

"Pre-computing" means working out part of an answer ahead of time, during the nightly refresh, and storing it, so
the question only has to read the stored result. It makes answers fast, but every stored result is one more thing
the refresh must rebuild and one more place where numbers could drift from the detail.

What to pre-compute depends on **which questions miss the 2-second budget on the reporting layer itself**, not on
the clinical schema. The star schema, the bridges and the cleaning (ADR 0001, 0002) already remove much of the work
the baseline queries do. Deciding now would mean guessing. So this ADR records the evidence so far and the
candidates, and the decision is made with the phase 5 timings at 4× and 12×.

## Context: the evidence so far

### The questions are far over budget on the clinical schema

Warm median of 5 runs against `clinical` as delivered (`benchmarks/results.md`); **4× is the scale-up script's
default; 12× is three times that default** (554,752 and 1,664,256 encounters):

| Question | 4× | 12× | Rows returned |
| --- | --- | --- | --- |
| Q1 Specialty workload | 3,456.4 ms | 16,596.5 ms | 864 |
| Q2 Conditions and treatments | 7,600.0 ms | 72,252.1 ms | 555 |
| Q3 Readmissions | 4,200.1 ms | 17,363.2 ms | 12 |
| Q4 Revenue | 4,336.3 ms | 12,391.0 ms | 288 |

Why, from the plans: every question reads the **whole history** every time; its sorts and hash tables exceed the
default 4 MB of working memory and spill to disk (about 900 MB of temporary files for Q2 at 12×); Q3's self-join
builds every pair of a patient's visits and discards 4.6 million at 12×. Each answer is a few hundred rows at most,
computed from millions.

### Indexes don't help (`experiments/indexing/README.md`)

On a copy of the clinical schema with six indexes chosen from those plans:

- **PostgreSQL used none of them** in any of the eight plans (4 questions × 2 sizes): reading whole tables straight
  through is cheaper than fetching every row through an index.
- **Forcing them made three of four runs slower** (Q3 2.4× slower at 4×, 2.1× at 12×; Q2 2.0× slower at 4×); the
  fourth (Q2 at 12×) was 7% faster and still 21× over budget.
- They cost **65% more storage** and made **every write 2.1 to 2.5 times slower** for the batch tested.

Conclusion: the time goes into **re-doing the same whole-history work on every run**. An index can find a few rows
fast; these questions need all of them. That points at doing the heavy work once per refresh, but only where the
reporting layer alone isn't fast enough.

## Candidates (not decided)

| # | Candidate | One row is | Expected size | Serves | What it saves at query time | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| C0 | **Nothing pre-computed**: the four questions read the star schema directly | n/a | n/a | all | nothing extra; relies on the narrower, cleaned tables | may still miss 2 s at 12× for Q2 and Q3 |
| C1 | **Monthly workload summary** | one specialty × visit type × month: visits, empty visits, distinct patients | about 864 rows (baseline Q1 answer size) | Q1 | the big sort to count distinct patients | distinct patients are correct per month only; they can't be added across months (a patient seen in two months counts twice) |
| C2 | **Diagnosis-procedure pair counts** with expected count and lift | one condition × procedure pair | 300 rows (`diagnosis_procedure_pairs.csv`) | Q2 | the pair explosion and its disk sort (the slowest question: 72.3 s at 12×) | none for network-wide Q2; any new filter (by specialty, by year) needs a new pre-computation or a live query |
| C3 | **Readmission index-stay table** | one closed visit (a possible index stay): its next visit, the gap in days, and every hole's yes/no flag | 138,123 rows at 1× (RDM-01); 29,020 if limited to inpatient stays (RDM-02) | Q3 | the self-join that pairs each patient's visits | must be recomputed for every patient touched by a refresh (ADR 0005). Keeping the flags (not the final rate) lets Q3 show any variant, e.g. with and without the death rules (RDM-19), without re-pairing visits |
| C4 | **Monthly revenue summary** | one specialty × month: charged, collected, bill count | about 288 rows (baseline Q4 answer size) | Q4 | the join of bills to visits and the grouping sort | low: both measures are plain sums, so they add up across months and specialties |

How they would be built, if chosen:

- **Plain summary tables rebuilt inside the nightly refresh transaction** (ADR 0005): readable `INSERT … SELECT`
  files, rebuilt in the same transaction as the fact, so readers never see a summary out of step with the detail.
- or **materialized views** (a stored query result PostgreSQL can refresh) with `REFRESH MATERIALIZED VIEW
  CONCURRENTLY`, which needs a unique index on the view and lets readers keep reading during the refresh.
- Indexes **on the reporting tables** are allowed (the clinical schema is never touched) and are a cheaper first step
  for any question that filters to a few rows; they would not help the four whole-network questions for the reasons
  the experiment showed.

## Decision (to be made in phase 5)

Proposed rules for the decision, so it can't drift into "pre-compute everything":

1. Time each question against the reporting layer with the same harness and rules as the baseline (1 cold run +
   median of 5 warm, 4× and 12×, plans with `EXPLAIN (ANALYZE, BUFFERS)`).
2. **Pre-compute only a question that misses 2 seconds at 12×**, or that is so close to it that normal noise on
   this hardware would cross it (the baseline saw the same plan vary by up to 2× between runs).
3. Pick the **smallest** candidate that brings it under budget, and keep the detail it is built from, so a reader
   can always check a summary against the fact.
4. Every pre-computed table is rebuilt by the refresh in the same transaction as its source (ADR 0005) and comes
   with a reconciliation check (the summary's totals equal the fact's totals).

## Alternatives considered (so far)

| Alternative | Status | Evidence |
| --- | --- | --- |
| Indexes on the clinical schema | **rejected**: unused by the planner, slower when forced, writes 2.1–2.5× slower, and forbidden by the constraint never to touch `clinical` | `experiments/indexing/README.md` |
| Tuning memory (`work_mem`) so sorts stay in memory | **rejected**: the server must run on default settings (1 CPU, 1 GB RAM, no `postgresql.conf` tuning) | CLAUDE.md constraint 6 |
| Pre-computing every question up front | **not chosen**: adds rebuild work and drift risk for questions that may already be fast on the star schema | work plan, phase 5 |
| A different product (MongoDB, a cache) | **out of scope this year** ("no new products"); see the NoSQL memo | lab brief constraints |

## Consequences (expected)

- If C0 is enough, the reporting layer stays as simple as the star schema: nothing to keep in step.
- Each candidate chosen adds one readable SQL file to the refresh and one reconciliation check.
- Pre-computed answers are only as fresh as the last refresh (nightly, ADR 0005); that is the same freshness as the
  rest of the reporting layer, so it adds no new staleness.

## What this cannot do

- Make an **ad-hoc question** fast if it isn't one of the four: a new filter or breakdown either reads the star
  schema directly or needs its own pre-computation.
- Remove the pairing work of Q2 and Q3 from the refresh: pre-computing moves it from meeting time to night time; it
  doesn't make it disappear. The refresh must still fit its window (ADR 0005).
