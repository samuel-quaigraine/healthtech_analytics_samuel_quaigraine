# Indexing experiment: would "just add indexes to the clinical database" work?

Half the team wants to fix the reports by adding indexes to the clinical database. This experiment tests that
with numbers, on **copies** of the schema. `clinical` is never touched.

**4× is the scale-up script's default; 12× is three times that default** (554,752 and 1,664,256 encounters).

## What was built (`indexing_setup.sql`)

In `healthtech_4x` and `healthtech_12x`, two copies of `clinical` (`CREATE TABLE … AS SELECT`, same primary keys):

- **`clinical_plain`**: tables and primary keys only, exactly what `clinical` has. The control.
- **`clinical_indexed`**: the same, plus six indexes chosen from the baseline plans (`benchmarks/results.md`),
  columns compared with `=` first, then range or sort columns; `INCLUDE` columns let a query read the index alone
  (an "index-only scan"):

| Index | Columns | Aimed at |
| --- | --- | --- |
| `encounters_patient_admission_idx` | `(patient_id, admission_date) INCLUDE (encounter_id)` | Q3's self-join: patient `=`, admission date in a 30-day range |
| `diagnoses_encounter_idx` | `(encounter_id) INCLUDE (icd10_code, icd10_description)` | Q2's join of diagnoses to procedures |
| `procedures_encounter_idx` | `(encounter_id) INCLUDE (cpt_code, cpt_description)` | the other side of Q2's join |
| `billing_encounter_idx` | `(encounter_id) INCLUDE (billed_at, charge_amount, paid_amount)` | Q4's join of bills to visits |
| `encounters_provider_idx` | `(provider_id)` | "index the foreign keys": every question joins visits to providers |
| `encounters_department_idx` | `(department_id)` | the other foreign key the questions join on |

No index targets Q1: its cost is one sort by a `coalesce(...)` of three joined tables, which no index can provide.
Both copies were `VACUUM ANALYZE`d (fresh statistics, and the visibility map that index-only scans need).

## Results

### Before / after (warm median of 5 runs, ms; same harness as the baseline)

| Question | Scale | Baseline (`clinical`) | Plain copy (control, no new index) | Indexed copy | New index used by the plan? | Indexed within 2 s? |
| --- | --- | --- | --- | --- | --- | --- |
| Q1 | 4× | 3,456.4 | 1,922.7 | 1,902.6 | **no** | yes, but so is the plain copy |
| Q2 | 4× | 7,600.0 | 11,579.5 | 11,971.9 | **no** | no |
| Q3 | 4× | 4,200.1 | 4,307.5 | 4,073.5 | **no** | no |
| Q4 | 4× | 4,336.3 | 1,809.0 | 4,942.5 | **no** | no |
| Q1 | 12× | 16,596.5 | not run | 15,273.8 | **no** | no |
| Q2 | 12× | 72,252.1 | not run | 46,098.9 | **no** | no |
| Q3 | 12× | 17,363.2 | not run | 14,927.8 | **no** | no |
| Q4 | 12× | 12,391.0 | not run | 12,742.9 | **no** | no |

Timings: `benchmarks/results/indexed/` and `benchmarks/results/clinical_plain/` (plans and runs),
`benchmarks/results/timings.csv`.

**The key fact is in the plans, not the timings: not one of the eight indexed plans uses a new index.** Every
one reads every table in full (`Parallel Seq Scan on encounters / diagnoses / procedures / billing`) with the same
joins, hash batches and disk sorts as the baseline. PostgreSQL ignored the indexes on purpose: each question reads
every row, and reading a table straight through is cheaper than fetching hundreds of thousands of rows one index
entry at a time.

So the differences in the table are **not caused by the indexes**:
- The plain copy, which has no new index, is as fast as the indexed copy for Q1 at 4× (1,922.7 vs 1,902.6 ms):
  Q1's dip under 2 seconds comes from the freshly copied and vacuumed tables, or from noise, not from indexing.
- The same plan varies a lot on this laptop: Q4 at 4× took 1,809.0 ms on the plain copy and 4,942.5 ms on the
  indexed copy with an identical plan, and baseline Q2 at 12× ranged from 49.3 to 81.4 s across its five warm runs
  (`benchmarks/results/timings.csv`). Differences of that size between layers are within the noise.

### Forcing the indexes (`forced_index.sql`)

To check the planner was right, Q3 and Q2 were rerun on the indexed copy with full table scans and hash joins
switched off for that session only (`SET enable_seqscan = off; SET enable_hashjoin = off`), so it had to use the
indexes. Execution times from `EXPLAIN ANALYZE`:

| Question | Scale | Normal plan (indexes ignored) | Indexes forced | Effect |
| --- | --- | --- | --- | --- |
| Q3 readmissions | 4× | 3,204.6 ms | 7,541.8 ms | 2.4× **slower** |
| Q3 readmissions | 12× | 13,805.7 ms | 29,285.8 ms | 2.1× **slower** |
| Q2 conditions and treatments | 4× | 7,787.0 ms | 15,788.9 ms | 2.0× **slower** |
| Q2 conditions and treatments | 12× | 44,916.8 ms | 41,987.2 ms | 7% faster, still 21× over budget |

With the indexes forced, Q3 looks up each discharge's patient in the index one by one: 552,492 lookups at 4×, in a
nested loop over `Parallel Index Scan using encounters_patient_admission_idx`. Q2 walks both covering indexes in
visit order (`Merge Join` over two `Index Only Scan`s). The work is the same, just done in smaller pieces: Q3 still
pairs every visit of a patient, Q2 still produces 2.8 million diagnosis-procedure rows at 12× and still sorts them on
disk to count distinct visits. The planner was right.

### Write cost (`write_cost.sql`)

The same batch of **10,000 new visits with their 18,566 diagnoses, 9,214 procedures and 9,857 bills (47,637 rows)**
inserted into each copy, three rounds alternating the order, each rolled back so the copies stay unchanged:

| Scale | Plain copy (primary keys only, like `clinical`): median (3 runs) | Indexed copy: median (3 runs) | Slowdown |
| --- | --- | --- | --- |
| 4× | 193.7 ms (262.5 / 163.1 / 193.7) | 468.9 ms (793.4 / 468.9 / 311.9) | **2.4×** |
| 12× | 194.1 ms (194.1 / 148.1 / 228.5) | 357.9 ms (818.2 / 357.9 / 337.7) | **1.8×** |

Every insert now also has to update six more indexes. Per visit the absolute time is small, but it is paid on
**every** write of the bedside system. The ratio varies between runs on this laptop (the same round on the two copies ranges from
1.5× to 4.2× slower), so read it as "roughly twice as slow".

### Storage and build time

| Scale | Tables | Primary-key indexes | New indexes | New indexes as share of tables | Build time (6 indexes) |
| --- | --- | --- | --- | --- | --- |
| 4× | 234.5 MB | 60.0 MB | 153.4 MB | **65.4%** | 3.6 s |
| 12× | 700.5 MB | 179.5 MB | 459.6 MB | **65.6%** | 12.1 s |

The covering indexes are big because they repeat columns: at 12× the diagnoses index is 215.2 MB on a 263.5 MB
table, the procedures index 108.5 MB on 137.5 MB. Full list per index: `results/<scale>/setup_output.txt`.

## Locking risk on the live system

Adding an index is not free even before it is used:

- A normal **`CREATE INDEX`** takes a `SHARE` lock on the table: reads continue, but **every INSERT, UPDATE and
  DELETE waits** until the build finishes. On the clinical system that means bedside writes stall for the length of
  the build (12 seconds in total at 12× here, on an idle copy; longer on a busy server with a bigger table).
- **`CREATE INDEX CONCURRENTLY`** lets writes continue, but scans the table twice, waits for every open transaction
  to finish, can't run inside a transaction block, and if it fails leaves an **invalid** index behind that must be
  dropped by hand. Here it took 4,223.7 ms for the diagnoses index at 12× against 3,859.5 ms for the normal build
  (one run each on an idle server, `results/12x/concurrent_build_output.txt`). That 9% difference is within this
  laptop's run-to-run noise, so the honest reading is "about the same time when nothing else is running".

PostgreSQL 16 documentation:
- [CREATE INDEX, "Building Indexes Concurrently"](https://www.postgresql.org/docs/16/sql-createindex.html#SQL-CREATEINDEX-CONCURRENTLY)
- [13.3 Explicit Locking](https://www.postgresql.org/docs/16/explicit-locking.html) (which lock blocks what)
- [11.2 Index Types](https://www.postgresql.org/docs/16/indexes-types.html) and
  [11.9 Index-Only Scans and Covering Indexes](https://www.postgresql.org/docs/16/indexes-index-only-scans.html)

## Verdict

**Indexes alone bring none of the four questions under 2 seconds at 12×, and at 4× the only question under budget
(Q1) is just as fast on the copy without the new indexes.** For these questions the planner doesn't use the indexes
at all, and forcing it to makes three of the four forced runs slower.

Why indexes can't fix these questions:
- An index helps find **a few rows quickly**. Every one of the four questions reads **the whole history** every time
  (every visit, every diagnosis, every bill), so there are no "few rows" to find.
- **Q3 (readmissions):** the index changes how a patient's visits are found, not how many pairs are built; the
  self-join still pairs every visit of every patient (4.6 million pairs discarded at 12×).
- **Q2 (many-to-many):** the diagnosis × procedure rows still multiply (2.8 million at 12×) and must still be sorted
  to count each visit once; no index removes that.
- **Q1 and Q4:** they group by a specialty built from three joined tables; no index provides that order, so the big
  sort stays.

What indexing would cost the clinical system: **65% more storage** (new indexes against table data; 52% more than
tables plus their primary keys today), **every write 1.8 to 2.4 times slower** for the
batch tested, and **writes blocked during each build** unless built concurrently. That is the bedside risk the DBA
is protecting against, for no gain on these questions.

This settles the "add indexes to the clinical database" side of the team split with evidence: it doesn't make the
four questions fast enough, and it makes the clinical system slower to write. The questions spend their time
**re-doing the same whole-history work on every run**, which points at doing that work once, ahead of time, in a
separate layer; that decision is ADR 0003.

## Files and how to rerun

| File | What |
| --- | --- |
| `indexing_setup.sql` | builds `clinical_plain` and `clinical_indexed`, times each index, reports sizes |
| `write_cost.sql` | the 47,637-row insert into both copies, 3 rounds, rolled back |
| `forced_index.sql` | Q3 and Q2 with the indexes forced (session settings only) |
| `concurrent_build.sql` | rebuilds the largest index with `CREATE INDEX CONCURRENTLY` |
| `results/<scale>/*_output.txt` | the raw output of each script |

```bash
for s in 4x 12x; do
  DB=healthtech_$s ./scripts/psql.sh experiments/indexing/indexing_setup.sql > experiments/indexing/results/$s/setup_output.txt
  for q in q1_specialty_workload:q1 q2_conditions_treatments:q2 q3_readmissions:q3 q4_revenue:q4; do
    ./benchmarks/run_benchmark.sh healthtech_$s clinical_indexed baseline/queries/${q%%:*}.sql ${q##*:}
    # the control (plain copy) was timed at 4x only
    [ "$s" = 4x ] && ./benchmarks/run_benchmark.sh healthtech_$s clinical_plain baseline/queries/${q%%:*}.sql ${q##*:}
  done
  DB=healthtech_$s ./scripts/psql.sh experiments/indexing/write_cost.sql   > experiments/indexing/results/$s/write_cost_output.txt
  DB=healthtech_$s ./scripts/psql.sh experiments/indexing/forced_index.sql > experiments/indexing/results/$s/forced_index_output.txt
done
DB=healthtech_12x ./scripts/psql.sh experiments/indexing/concurrent_build.sql > experiments/indexing/results/12x/concurrent_build_output.txt
```
