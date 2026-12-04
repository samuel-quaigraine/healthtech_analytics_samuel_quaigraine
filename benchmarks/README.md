# Benchmarks

One harness times every question on every layer and scale, so the numbers are comparable.

```bash
benchmarks/run_benchmark.sh <database> <schema> <query.sql> <label>
benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q1_specialty_workload.sql q1
```

Sizes: **4× is the scale-up script's default; 12× is three times that default** (the brief's "default factor" and
"3×"). 4× = 554,752 encounters, 12× = 1,664,256 (see `findings/scaled_data/README.md`).

## Measurement template

For each query:

1. **Cold run.** The database container is restarted (`docker compose restart db`), the harness waits until it is
   healthy, then runs the query once.
2. **Warm runs.** Five more runs, straight after, in one session. The **median** of the five is reported, with every
   run listed.
3. **How a run is timed.** psql with `\timing on` and `\o /dev/null`: the real query runs in full and its rows are
   thrown away on the client, so the time covers planning, execution and sending the rows, but not printing them.
   The query is never wrapped in `SELECT count(*) FROM (...)` (the planner would skip work) and never given a
   `LIMIT` (it changes the plan).
4. **Then, separately,** `EXPLAIN (ANALYZE, BUFFERS)` runs the query once more and saves the plan: what PostgreSQL
   actually did, with row counts, timings, buffer reads and disk spills per step. The plan run is not one of the
   timed runs (EXPLAIN ANALYZE adds its own overhead).
5. **Cap.** Each run is limited to 15 minutes with `statement_timeout` (a session setting, not a server setting); a
   run that hits it is recorded as "> 15 min".

Outputs:
- `results/<layer>/<scale>/<label>_timings.txt`: cold, warm runs, median, rows returned, encounters, date.
- `results/<layer>/<scale>/<label>_plan.txt`: the EXPLAIN (ANALYZE, BUFFERS) plan.
- `results/timings.csv`: one line per run of the harness (layer, scale, question, encounters, cold_ms,
  warm_median_ms, warm runs).

Layers: `baseline` = schema `clinical` as delivered; `clinical_plain` = a copy with primary keys only, the control
for the indexing experiment (4× only); `indexed` = `clinical_indexed`, the same copy plus six indexes
(`experiments/indexing/`); `reporting` = the
reporting layer: labels `q1`..`q4` are the live queries (pre-computed tables, ADR 0003), `q1_from_fact`..`q4_from_fact`
the same questions computed from the fact table (`reporting/queries/from_fact/`).

## Environment

PostgreSQL 16.16 (image `postgres:16.16`; Docker 29.9.2, Compose v5.6.1, see the root README), Docker container limited to **1 CPU and 1 GB of memory**, **default PostgreSQL settings** (no
`postgresql.conf` changes, no `-c` flags). The container's `/dev/shm` is 512 MB (Docker's default of 64 MB is too
small for PostgreSQL's default parallel query workers at 4×; see `findings/scaled_data/README.md`). Defaults that
matter for these plans: `work_mem` = 4 MB (sorts and hashes larger than that spill to disk), `shared_buffers` =
128 MB, up to 2 parallel workers per query (on one CPU they share that CPU).

## Limitations, honestly

- **A cold run is only partly cold.** Restarting the container empties PostgreSQL's own cache (shared buffers), but
  the host operating system's file cache can survive the restart, so the "cold" run may still read some table pages
  from memory rather than disk. True cold-disk numbers would need the host's cache dropped, which a container can't
  do. Cold runs are therefore a lower bound on a truly cold start.
- **Laptop, not server.** The container runs under Docker Desktop on a Windows laptop; other programs share the
  machine. Five warm runs and the median reduce, but don't remove, that noise.
- **Rows go to /dev/null on the client.** Times include sending result rows to psql but not rendering them; a BI
  tool would add its own time on top.
- **Scaled data is cloned.** 4× and 12× repeat the sample's patterns with more patients (`findings/scaled_data`), so
  the timings reflect growth in volume, not new kinds of data.
