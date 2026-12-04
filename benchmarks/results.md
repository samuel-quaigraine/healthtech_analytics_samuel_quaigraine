# Timings

**4× is the scale-up script's default; 12× is three times that default.** 4× = 554,752 encounters (the brief's "about
half a million"); 12× = 1,664,256 encounters (the brief's "3×", about six years of 20% annual growth).

Latency budget: **under 2 seconds per question.** Method: 1 cold run (database restarted) + median of 5 warm runs,
real query output sent to `/dev/null`, no `count(*)` wrapper, no `LIMIT`; then a separate
`EXPLAIN (ANALYZE, BUFFERS)`. Hardware: 1 CPU, 1 GB RAM, default PostgreSQL settings. Every timing comes from
`benchmarks/run_benchmark.sh <database> <schema> <query file> <label>`, for example
`benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q1_specialty_workload.sql q1`; each run writes
`results/<layer>/<scale>/<label>_timings.txt` and `_plan.txt`. Details and limitations: [`README.md`](README.md). Raw numbers:
[`results/timings.csv`](results/timings.csv); plans: [`results/baseline/`](results/baseline/).

## Baseline: the four questions against `clinical` as-is

| Question | Scale | Encounters | Rows returned | Cold (ms) | Warm median (ms) | Within 2 s? |
| --- | --- | --- | --- | --- | --- | --- |
| Q1 Specialty workload | 4× | 554,752 | 864 | 3,243.8 | 3,456.4 | ✗ (1.7× over) |
| Q2 Conditions and treatments | 4× | 554,752 | 555 | 11,592.8 | 7,600.0 | ✗ (3.8× over) |
| Q3 Readmissions | 4× | 554,752 | 12 | 2,438.2 | 4,200.1 | ✗ (2.1× over) |
| Q4 Revenue | 4× | 554,752 | 288 | 2,105.0 | 4,336.3 | ✗ (2.2× over) |
| Q1 Specialty workload | 12× | 1,664,256 | 864 | 11,629.4 | 16,596.5 | ✗ (8.3× over) |
| Q2 Conditions and treatments | 12× | 1,664,256 | 555 | 73,710.4 | 72,252.1 | ✗ (36× over) |
| Q3 Readmissions | 12× | 1,664,256 | 12 | 18,704.1 | 17,363.2 | ✗ (8.7× over) |
| Q4 Revenue | 12× | 1,664,256 | 288 | 10,282.1 | 12,391.0 | ✗ (6.2× over) |

**No question meets the 2-second budget at either size.** From 4× to 12× (three times the data), the warm medians
grow 4.8× (Q1), 9.5× (Q2), 4.1× (Q3) and 2.9× (Q4): Q1, Q2 and Q3 get slower faster than the data grows.

Notes on the numbers:
- **12× Q2 was run twice.** The first attempt was discarded and its output not kept, because its session contained
  about an hour of wall-clock time with no recorded cause. The rerun is the recorded result
  (`results/baseline/12x/q2_timings.txt`).
- Its five warm runs took 49.3 to 81.4 seconds: the laptop adds a lot of noise at this size, but every run is 25 to
  41 times over budget.
- **Some cold runs beat the warm median** (Q1, Q3 and Q4 at 4×; Q1 and Q4 at 12×). The "cold" run is only partly cold
  (the host's file cache survives the restart, see `README.md`), and the warm runs vary by up to 2.2× on this laptop.
  The conclusion is the same for every run: all are over budget.

## Why each question is slow (read from the plans)

Three things recur in every plan:
- **Every table is read in full** (`Seq Scan`): the only indexes are the primary keys, and each question touches
  every visit anyway.
- **Sorts and hash tables don't fit in memory.** PostgreSQL's default `work_mem` is 4 MB per sort or hash; anything
  bigger is split into batches or written to temporary files on disk (`external merge Disk: …`, `Batches: 8`).
- **The planner guesses the number of result groups badly**, because the groups are built from expressions it has no
  statistics for, so it plans for hundreds of thousands of groups when there are a few hundred.

### Q1 Specialty workload: one big sort that spills to disk

- PostgreSQL reads all 554,752 visits and joins them to the small lookup tables: cheap in itself.
  `Seq Scan on encounters e (… rows=554752 …) (actual time=0.048..112.350 rows=554752 loops=1)`
- To count *distinct* patients per specialty, visit type and month, it must sort every visit by those groups and by
  patient. The sort doesn't fit in 4 MB and spills to disk; that sort is most of the time (the join finishes at 1.2 s,
  the sort ends at 3.7 s).
  `Sort Method: external merge  Disk: 23872kB` (4×); at 12× three workers each write about 24 MB
  (`Disk: 24160kB`, `23736kB`, `23760kB`).
- The planner expected 554,752 groups and got 864, because the specialty is a `coalesce(...)` of three columns it
  can't estimate. `GroupAggregate (… rows=554752 …) (actual … rows=864 loops=1)`

### Q2 Conditions and treatments: the many-to-many join explodes, then sorts on disk

- Every diagnosis is matched with every procedure on the same visit. At 4×, joining the 1,022,448 diagnoses
  with the 505,508 procedures on their visit gives 948,072 diagnosis-procedure rows; at 12×, about 2.8 million.
  `Parallel Hash Join (… rows=486459 …) (actual … rows=316024 loops=3)` (4×: 316,024 per worker × 3)
- The hash table for that join doesn't fit in memory and is split into batches written to disk: `Batches: 8` (4×),
  `Batches: 32` (12×).
- Counting *distinct visits* per pair then needs a sort of all those rows, which spills heavily:
  `Sort Method: external merge  Disk: 31912kB`, `Worker 0: … Disk: 33200kB`, `Worker 1: … Disk: 34800kB` (4×),
  about 100 MB per worker at 12× (`Disk: 100128kB`, `98328kB`, `101208kB`).
  In total the 12× query writes and reads back about 115,000 temporary blocks (8 kB pieces of work that did not
  fit in memory and went to disk; about 900 MB):
  `temp read=114673 written=115043`.
- Expected 166,500 groups, got 555: `GroupAggregate (… rows=166500 …) (actual … rows=555 loops=1)`.
- This is why Q2 grows fastest (9.5× for 3× the data): the pair rows grow with the data, and the sort falls further
  out of memory.

### Q3 Readmissions: the self-join builds every pair of a patient's visits, then throws most away

- To find "a new visit within 30 days", every discharge is joined to **every** visit of the same patient, and only
  then is the 30-day condition checked. Most pairs fail it:
  `Rows Removed by Join Filter: 1518696` (4×), `Rows Removed by Join Filter: 4556088` (12×).
- The hash table on the patient ID doesn't fit in memory: `Batches: 8` (4×), `Batches: 16` (12×).
- The 601,677 joined discharge-visit rows (200,559 per worker × 3) are then sorted and grouped, spilling again: `Sort Method: external merge  Disk: 5648kB` (4×),
  `Disk: 16664kB` (12×) per worker.
- The join itself is most of the time (it runs until about 3.7 s of the 5.1 s plan at 4×, 13.1 s of 19.4 s at 12×).

### Q4 Revenue: a full join of bills and visits, then a sort to group

- All 546,448 bills are joined to all 554,752 visits; the hash table spills into batches: `Batches: 8` (4×),
  `Batches: 16` (12×).
- Grouping by specialty and month sorts every bill, on disk: `Sort Method: external merge  Disk: 7384kB` (4×),
  `Disk: 22896kB` (12×) per worker.
- Expected 546,448 groups, got 288: `Finalize GroupAggregate (… rows=546448 …) (actual … rows=288 loops=1)`.
- Q4 is the cheapest of the four, but still over budget at 4×.

### What the plans say, in one line

Each question reads and reshuffles the whole history of visits every time it runs, and the reshuffling no longer
fits in memory. Whether indexes can change that is tested next, on a copy of the schema
(`experiments/indexing/`).

## Reporting layer: the same four questions, after the redesign

Same harness, same rules (1 cold run + median of 5 warm runs, no `count(*)` wrapper, no `LIMIT`, plans with
`EXPLAIN (ANALYZE, BUFFERS)`), same databases. Two versions of the reporting queries were timed, because the first
answered the question ADR 0003 left open:

- **Star schema** (`reporting/queries/from_fact/`): each question computed from the fact table and the bridges on
  every request. Results: `results/reporting/<scale>/q*_from_fact_*.txt`.
- **Pre-computed** (`reporting/queries/`, the live version): each question reads a small table that the nightly
  refresh rebuilds (C1–C4 of ADR 0003). Results: `results/reporting/<scale>/q*_timings.txt`, `q*_plan.txt`.

Both versions give **byte-identical answers** at 1×, 4× and 12× (`reporting/results/<scale>/q*.csv` against
`reporting/results/<scale>/from_fact/q*.csv`).

### Warm median (cold run in brackets), every layer side by side

| Question | Scale | Clinical as delivered | Clinical + 6 indexes | Star schema | **Pre-computed** | Within 2 s? |
| --- | --- | --- | --- | --- | --- | --- |
| Q1 Specialty workload | 4× | 3,456.4 ms (3,243.8) | 1,902.6 ms (2,071.9) | 3,327.3 ms (3,671.7) | **4.2 ms** (12.8) | yes |
| Q2 Conditions and treatments | 4× | 7,600.0 ms (11,592.8) | 11,971.9 ms (13,253.9) | 4,214.3 ms (4,616.4) | **1.7 ms** (7.4) | yes |
| Q3 Readmissions | 4× | 4,200.1 ms (2,438.2) | 4,073.5 ms (2,455.1) | 1,806.1 ms (1,507.1) | **67.8 ms** (155.2) | yes |
| Q4 Revenue | 4× | 4,336.3 ms (2,105.0) | 4,942.5 ms (1,952.4) | 1,002.1 ms (1,134.3) | **12.9 ms** (61.2) | yes |
| Q1 Specialty workload | 12× | 16,596.5 ms (11,629.4) | 15,273.8 ms (13,805.1) | 16,434.3 ms (15,920.9) | **4.7 ms** (9.4) | yes |
| Q2 Conditions and treatments | 12× | 72,252.1 ms (73,710.4) | 46,098.9 ms (46,100.8) | 14,445.7 ms (13,879.8) | **2.5 ms** (4.9) | yes |
| Q3 Readmissions | 12× | 17,363.2 ms (18,704.1) | 14,927.8 ms (11,168.7) | 5,505.7 ms (5,893.5) | **348.8 ms** (270.6) | yes |
| Q4 Revenue | 12× | 12,391.0 ms (10,282.1) | 12,742.9 ms (5,957.6) | 2,916.9 ms (2,089.8) | **86.3 ms** (60.8) | yes |

(Clinical + indexes: from `results/indexed/<scale>/q*_timings.txt`, explained in `experiments/indexing/README.md`.)

**All four questions now answer in under 2 seconds at both sizes; the slowest, Q3 at 12×, in about a third of a
second.** The star schema alone wasn't enough: at 12× every question still missed the budget, Q1 by as much as the
baseline. That is what decided ADR 0003.

### Why the star schema alone was still slow (12× plans, `results/reporting/12x/q*_from_fact_plan.txt`)

The cleaned, narrower tables helped Q2 (72 s → 14 s), Q3 and Q4, but each question still re-did whole-history work
on every request, and that work still didn't fit in the default 4 MB of working memory:

- **Q1** still counts *distinct* patients per specialty, visit type and month, which means sorting all 1,661,124
  visits, on disk: `Sort Method: external merge  Disk: 25808kB` (and about the same in each of two parallel
  workers). The sort is 12 of the 16.4 seconds (warm median). No table design avoids it: "distinct patients" is a sort.
- **Q2** no longer sorts the pairs (the bridges' primary keys make each join row one visit), but working out how many
  visits have a diagnosis *and* a procedure still joins the two bridges in full; the hash tables spill
  (`Batches: 16`, `temp read=65088 written=66048`: about 500 MB through temporary files).
- **Q3** must put every visit next to the same patient's next one: a sort of the whole fact table by patient
  (`WindowAgg … rows=1661124`; WindowAgg is the step that compares each visit with the next one), partly on disk.
- **Q4** has nothing to sort, but reads the whole fact table every time.

### Why the pre-computed version is fast (`results/reporting/12x/q*_plan.txt`)

The same work is done once a night by the refresh, and the questions read the result:

- **Q1** reads 864 rows of `agg_monthly_workload`; **Q2** reads 300 rows of `agg_condition_treatment_pairs` and
  works out expected counts and lift on the fly; both answer in under 5 ms at 12×.
- **Q4** reads 288 rows of `agg_monthly_revenue` (well under 1 ms); most of its 86 ms is finding the 3,732 bills for
  missing visits (311 at 1×) in the quality log for the reconciliation line.
- **Q3** reads `readmission_index_stay`: 682,128 possible index stays at 12× (the four pre-computed tables C1–C4 take 125 MB together), each with its next visit
  already found and one yes/no column per hole of the definition. Scanning and filtering it takes about a third of a
  second (`Seq Scan on readmission_index_stay … rows=309804`, `Execution Time: 380.824 ms`). It is kept at stay level,
  not as a finished rate, so the death-rule variant and the two choices left to Dr. Mensah in ADR 0006 are filters,
  not new calculations.

### What it costs

The heavy work moves to the night. Rebuilding the four tables adds to every refresh
(`reporting/refresh/SCHEDULE.md`; the "before" times are single runs whose output was not saved, so read
them as indicative):

| Scale | Nightly refresh (before → with C1–C4) | Weekly full reload (before → with C1–C4) |
| --- | --- | --- |
| 1× | 11.2 s → 12.6 s | 32.3 s → 30.4 s |
| 4× | 39.1 s → 56.0 s | 1 min 58 s → 2 min 57 s |
| 12× | 2 min 12 s → 3 min 26 s | 6 min 43 s → 9 min 47 s |

Both still fit easily in a night. The answers are only as fresh as the last refresh, which was already true of the
whole reporting layer (ADR 0005).
