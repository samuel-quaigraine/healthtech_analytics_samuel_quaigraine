#!/usr/bin/env bash
# Start PostgreSQL, create the clinical schema and load the extract, then check row counts.
#
#   scripts/load_extract.sh              the sample (source/data) into the default database ($POSTGRES_DB)
#   scripts/load_extract.sh --scale 1    the sample into database healthtech_1x
#   scripts/load_extract.sh --scale 4    source/data/scaled/4x  into healthtech_4x
#   scripts/load_extract.sh --scale 12   source/data/scaled/12x into healthtech_12x
#
# Scaled CSVs come from scripts/scale_up.py, which writes them to source/data/scaled/<N>x/data/ so the
# delivered source/load.sql (reading data/<table>.csv) runs unchanged from source/data/scaled/<N>x/.
# Every database gets the unmodified clinical schema from source/schema.sql. Safe to re-run:
# schema.sql drops and recreates the clinical schema. Prints the load time and the database size.
set -euo pipefail

cd "$(dirname "$0")/.."
# Stop Git Bash on Windows from rewriting container paths into Windows paths.
export MSYS_NO_PATHCONV=1

CONTAINER=healthtech-db
TIMEOUT=60

scale=""
if [ "${1:-}" = "--scale" ]; then
  scale="${2:-}"
  case "$scale" in
    1|4|12) ;;
    *) echo "ERROR: --scale must be 1, 4 or 12" >&2; exit 1 ;;
  esac
elif [ $# -gt 0 ]; then
  echo "Usage: $0 [--scale 1|4|12]" >&2
  exit 1
fi

# Database, working folder (the one holding data/) and multiplier for the expected row counts.
if [ -z "$scale" ]; then
  db=""                       # empty = the container's default $POSTGRES_DB
  workdir=/work/source
  factor=1
elif [ "$scale" = "1" ]; then
  db=healthtech_1x
  workdir=/work/source
  factor=1
else
  db="healthtech_${scale}x"
  workdir="/work/source/data/scaled/${scale}x"
  factor="$scale"
  if [ ! -f "source/data/scaled/${scale}x/data/encounters.csv" ]; then
    echo "ERROR: source/data/scaled/${scale}x/data/ not found. Run: python scripts/scale_up.py --factor $scale" >&2
    exit 1
  fi
fi

# Run psql inside the container against the chosen database ($DB, or $POSTGRES_DB when empty).
dbpsql() {
  docker compose exec -T -e DB="$db" "$@"
}

echo "==> Starting container"
docker compose up -d

echo "==> Waiting for $CONTAINER to be healthy (timeout ${TIMEOUT}s)"
elapsed=0
until [ "$(docker inspect -f '{{.State.Health.Status}}' "$CONTAINER" 2>/dev/null || true)" = "healthy" ]; do
  if [ "$elapsed" -ge "$TIMEOUT" ]; then
    echo "ERROR: $CONTAINER was not healthy after ${TIMEOUT}s. Check: docker compose logs db" >&2
    exit 1
  fi
  sleep 2
  elapsed=$((elapsed + 2))
done
echo "    healthy after ${elapsed}s"

if [ -n "$db" ]; then
  echo "==> Creating database $db if it doesn't exist"
  exists=$(dbpsql db sh -c 'psql -X -At -U "$POSTGRES_USER" -d postgres -c "SELECT 1 FROM pg_database WHERE datname = '"'$db'"'"' | tr -d '\r')
  if [ "$exists" != "1" ]; then
    dbpsql db sh -c 'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres -c "CREATE DATABASE '"$db"'"'
  fi
fi

start=$SECONDS
echo "==> Running schema.sql (database: ${db:-default})"
dbpsql -w /work/source db sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "${DB:-$POSTGRES_DB}" -f schema.sql'

echo "==> Running load.sql from $workdir"
dbpsql -w "$workdir" db sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "${DB:-$POSTGRES_DB}" -f /work/source/load.sql'
load_seconds=$((SECONDS - start))

echo "==> Checking row counts (factor $factor)"
# Expected rows per table come from the CSVs themselves: data lines = line count minus the header line
# (no field in the extract spans two lines, so one line is one row). Two checks:
#   1. each table holds exactly the rows of the CSV that load.sql read;
#   2. at 4x and 12x, that CSV has factor x the sample's rows, except the three reference tables, which
#      scale_up.py copies unchanged (findings/scaled_data, SCL-10).
reference=" specialties departments providers "
order=(specialties departments providers patients encounters diagnoses procedures billing)
host_dir="${workdir#/work/}/data"           # the folder load.sql read, as seen from the host

csv_rows() {
  echo $(( $(wc -l < "$1") - 1 ))
}

declare -A expected=()
scale_fail=0
for t in "${order[@]}"; do
  expected[$t]=$(csv_rows "$host_dir/$t.csv")
  if [ "$factor" != "1" ]; then
    sample=$(csv_rows "source/data/$t.csv")
    if [[ "$reference" == *" $t "* ]]; then want=$sample; else want=$(( sample * factor )); fi
    if [ "${expected[$t]}" != "$want" ]; then
      echo "FAIL: $host_dir/$t.csv has ${expected[$t]} rows; $want expected from the sample at ${factor}x" >&2
      scale_fail=1
    fi
  fi
done

query=""
for t in "${order[@]}"; do
  [ -n "$query" ] && query+=" UNION ALL "
  query+="SELECT '$t', count(*) FROM clinical.$t"
done

declare -A actual=()
while IFS='|' read -r t n; do
  actual[$t]=$n
done < <(dbpsql db sh -c \
  "psql -v ON_ERROR_STOP=1 -At -F'|' -U \"\$POSTGRES_USER\" -d \"\${DB:-\$POSTGRES_DB}\" -c \"$query\"" | tr -d '\r')

fail=0
printf '\n%-12s %10s %10s  %s\n' table expected actual result
printf '%-12s %10s %10s  %s\n' ------------ ---------- ---------- ------
for t in "${order[@]}"; do
  got="${actual[$t]:-missing}"
  if [ "$got" = "${expected[$t]}" ]; then
    result=PASS
  else
    result=FAIL
    fail=1
  fi
  printf '%-12s %10s %10s  %s\n' "$t" "${expected[$t]}" "$got" "$result"
done
echo

size=$(dbpsql db sh -c 'psql -X -At -U "$POSTGRES_USER" -d "${DB:-$POSTGRES_DB}" -c "SELECT pg_size_pretty(pg_database_size(current_database()))"' | tr -d '\r')
echo "Load time (schema + load + ANALYZE): ${load_seconds}s"
echo "Database size: $size"
echo

if [ "$fail" -ne 0 ] || [ "$scale_fail" -ne 0 ]; then
  echo "FAIL: row counts do not match the expected values." >&2
  exit 1
fi
echo "PASS: all 8 tables loaded with the expected row counts."
