# Timings

**4× is the scale-up script's default; 12× is three times that default.** 4× = 554,752 encounters (the brief's "about
half a million"); 12× = 1,664,256 encounters (the brief's "3×", about six years of 20% annual growth).

Latency budget: **under 2 seconds per question.** Method: 1 cold run (database restarted) + median of 5 warm runs,
real query output sent to `/dev/null`, no `count(*)` wrapper, no `LIMIT`; then a separate
`EXPLAIN (ANALYZE, BUFFERS)`. Details and limitations: [`README.md`](README.md). Raw numbers:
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
grow 4.8× (Q1), 9.5× (Q2), 4.1× (Q3) and 2.9× (Q4): Q2 and Q1 get slower faster than the data grows.

Notes on the numbers:
- **12× Q2 was run twice.** The first attempt (cold 49,135.4 ms, warm 37,829.9 / 44,682.6 / 37,795.6 / 44,616.2 /
  68,770.5 ms, median 44,616.2) sat inside a session with about an hour of unexplained wall-clock time, most likely
  the host pausing, so it was rerun; the rerun is the recorded result. Across the ten warm runs Q2 at 12× took 37.8
  to 81.4 seconds: the laptop adds a lot of noise at this size, but every run is 19 to 41 times over budget.
- **Some cold runs beat the warm median** (Q3 and Q4 at 4×, Q1 and Q4 at 12×). The "cold" run is only partly cold
  (the host's file cache survives the restart, see `README.md`), and the warm runs vary by up to 2× on this laptop.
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

- Every diagnosis is matched with every procedure on the same visit. At 4× that is 1,022,448 diagnoses × 505,508
  procedures → 948,072 diagnosis-procedure rows; at 12×, about 2.8 million.
  `Parallel Hash Join (… rows=486459 …) (actual … rows=316024 loops=3)` (4×: 316,024 per worker × 3)
- The hash table for that join doesn't fit in memory and is split into batches written to disk: `Batches: 8` (4×),
  `Batches: 32` (12×).
- Counting *distinct visits* per pair then needs a sort of all those rows, which spills heavily:
  `Sort Method: external merge  Disk: 31912kB`, `Worker 0: … Disk: 33200kB`, `Worker 1: … Disk: 34800kB` (4×),
  about 100 MB per worker at 12× (`Disk: 100128kB`, `98328kB`, `101208kB`).
  In total the 12× query writes and reads back about 115,000 temporary blocks (about 900 MB):
  `temp read=114673 written=115043`.
- Expected 166,500 groups, got 555: `GroupAggregate (… rows=166500 …) (actual … rows=555 loops=1)`.
- This is why Q2 grows fastest (9.5× for 3× the data): the pair rows grow with the data, and the sort falls further
  out of memory.

### Q3 Readmissions: the self-join builds every pair of a patient's visits, then throws most away

- To find "a new visit within 30 days", every discharge is joined to **every** visit of the same patient, and only
  then is the 30-day condition checked. Most pairs fail it:
  `Rows Removed by Join Filter: 1518696` (4×), `Rows Removed by Join Filter: 4556088` (12×).
- The hash table on the patient ID doesn't fit in memory: `Batches: 8` (4×), `Batches: 16` (12×).
- The 552,492 discharges are then sorted and grouped, spilling again: `Sort Method: external merge  Disk: 5648kB` (4×),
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
