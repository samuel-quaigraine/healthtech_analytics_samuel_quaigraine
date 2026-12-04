#!/usr/bin/env bash
# Time one query with the shared measurement template: 1 cold run + 5 warm runs (median), then a
# separate EXPLAIN (ANALYZE, BUFFERS).
#
#   benchmarks/run_benchmark.sh <database> <schema> <query.sql> <label>
#   benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q1_specialty_workload.sql q1
#
# - Layer = baseline (schema clinical), indexed (clinical_indexed), reporting (reporting), else the schema.
# - Scale = from the database name (healthtech_4x -> 4x).
# - Cold run: restarts the database container (empties PostgreSQL's shared buffers; the operating
#   system's file cache may survive, see benchmarks/README.md), waits until healthy, runs once.
# - Warm runs: 5 more runs in one session, right after the cold run; the median is reported.
# - Timing: psql \timing on, output sent to /dev/null (\o /dev/null), the real query as written: no
#   count(*) wrapper, no LIMIT. Each run is capped at 15 minutes (statement_timeout, a session setting
#   only) and recorded as "> 15 min" if it hits the cap.
# - Writes benchmarks/results/<layer>/<scale>/<label>_timings.txt and <label>_plan.txt, and appends one
#   line to benchmarks/results/timings.csv.
# The query file must hold exactly one statement and no SET search_path (the harness sets the schema).
set -euo pipefail

if [ $# -ne 4 ]; then
  echo "Usage: $0 <database> <schema> <query.sql> <label>" >&2
  exit 1
fi
db="$1"; schema="$2"; query="$3"; label="$4"

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
export MSYS_NO_PATHCONV=1

[ -f "$query" ] || { echo "ERROR: query file not found: $query" >&2; exit 1; }
case "$schema" in
  clinical)         layer=baseline ;;
  clinical_indexed) layer=indexed ;;
  reporting)        layer=reporting ;;
  *)                layer="$schema" ;;
esac
scale="${db#healthtech_}"
out_dir="benchmarks/results/$layer/$scale"
mkdir -p "$out_dir"
timings_file="$out_dir/${label}_timings.txt"
plan_file="$out_dir/${label}_plan.txt"
csv=benchmarks/results/timings.csv
WARM_RUNS=5
CAP=15min

# The query file as seen inside the container (the repo is mounted read-only at /work).
query_in_container="/work/${query#./}"

# Run psql inside the container against $db, reading the script from stdin.
run_psql() {
  docker compose exec -T -e DB="$db" db sh -c 'psql -X -q -U "$POSTGRES_USER" -d "$DB"'
}

# The session preamble: schema, the 15-minute cap, timing on, results to /dev/null.
preamble() {
  echo "SET search_path TO $schema, public;"
  echo "SET statement_timeout = '$CAP';"
  echo '\timing on'
  echo '\o /dev/null'
}

# Turn psql's "Time: 1234.567 ms" lines (or a timeout error) into one value per run.
parse_times() {
  tr -d '\r' | awk '
    /^Time: / { print $2; next }
    /canceling statement due to statement timeout/ { print "TIMEOUT" }'
}

wait_healthy() {
  for _ in $(seq 1 60); do
    [ "$(docker inspect -f '{{.State.Health.Status}}' healthtech-db 2>/dev/null)" = healthy ] && return 0
    sleep 2
  done
  echo "ERROR: database not healthy after restart" >&2
  exit 1
}

# The size of the scale: visits in clinical (the reporting schema has no encounters table; the copies
# clinical_plain / clinical_indexed hold the same rows, so every layer reports the same number).
encounters=$(echo "SELECT count(*) FROM clinical.encounters;" | docker compose exec -T -e DB="$db" db \
  sh -c 'psql -X -At -U "$POSTGRES_USER" -d "$DB"' | tr -d '\r')

echo "== $layer $scale $label ($encounters encounters): cold run (restarting the database)"
docker compose restart db >/dev/null
wait_healthy
cold=$({ preamble; echo "\\i $query_in_container"; } | run_psql 2>&1 | parse_times)

echo "== $layer $scale $label: $WARM_RUNS warm runs"
warm=$({ preamble; for _ in $(seq 1 "$WARM_RUNS"); do echo "\\i $query_in_container"; done; } \
       | run_psql 2>&1 | parse_times)

echo "== $layer $scale $label: EXPLAIN (ANALYZE, BUFFERS)"
{ echo "SET search_path TO $schema, public;"
  echo "SET statement_timeout = '$CAP';"
  echo "EXPLAIN (ANALYZE, BUFFERS)"
  cat "$query"
} | run_psql > "$plan_file" 2>&1 || true

# Median of the warm runs (any timeout makes the median a timeout too).
fmt_ms() { [ "$1" = TIMEOUT ] && echo "> 15 min" || printf '%.1f\n' "$1"; }
if echo "$warm" | grep -q TIMEOUT || [ -z "$warm" ]; then
  median=TIMEOUT
else
  median=$(echo "$warm" | sort -g | awk '{a[NR]=$1} END {print (NR%2 ? a[(NR+1)/2] : (a[NR/2]+a[NR/2+1])/2)}')
fi
[ -n "$cold" ] || cold=TIMEOUT
rows_returned=$(grep -m1 -oE 'actual time=[0-9.]+\.\.[0-9.]+ rows=[0-9]+' "$plan_file" | grep -oE '[0-9]+$' || echo "?")
warm_list=$(echo "$warm" | while read -r t; do fmt_ms "$t"; done | paste -sd ';' -)

{
  echo "layer:            $layer"
  echo "scale:            $scale"
  echo "database:         $db (schema $schema)"
  echo "query:            $query"
  echo "encounters:       $encounters"
  echo "rows returned:    $rows_returned"
  echo "cold run (ms):    $(fmt_ms "$cold")"
  echo "warm runs (ms):   $warm_list"
  echo "warm median (ms): $(fmt_ms "$median")"
  echo "measured:         $(date '+%Y-%m-%d %H:%M')"
} > "$timings_file"

[ -f "$csv" ] || echo "layer,scale,question,encounters,cold_ms,warm_median_ms,warm_runs" > "$csv"
echo "$layer,$scale,$label,$encounters,$(fmt_ms "$cold"),$(fmt_ms "$median"),\"$warm_list\"" >> "$csv"

cat "$timings_file"
