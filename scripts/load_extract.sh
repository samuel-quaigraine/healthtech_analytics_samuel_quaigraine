#!/usr/bin/env bash
# Start PostgreSQL, create the clinical schema and load source/data/*.csv,
# then check row counts. Safe to re-run: schema.sql drops and recreates
# the clinical schema.
set -euo pipefail

cd "$(dirname "$0")/.."
# Stop Git Bash on Windows from rewriting /work/source into a Windows path.
export MSYS_NO_PATHCONV=1

CONTAINER=healthtech-db
TIMEOUT=60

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

echo "==> Running schema.sql"
docker compose exec -T -w /work/source db sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f schema.sql'

echo "==> Running load.sql"
docker compose exec -T -w /work/source db sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f load.sql'

echo "==> Checking row counts"
declare -A expected=(
  [specialties]=12
  [departments]=33
  [providers]=318
  [patients]=40520
  [encounters]=138688
  [diagnoses]=255612
  [procedures]=126377
  [billing]=136612
)
order=(specialties departments providers patients encounters diagnoses procedures billing)

query=""
for t in "${order[@]}"; do
  [ -n "$query" ] && query+=" UNION ALL "
  query+="SELECT '$t', count(*) FROM clinical.$t"
done

declare -A actual=()
while IFS='|' read -r t n; do
  actual[$t]=$n
done < <(docker compose exec -T db sh -c \
  "psql -v ON_ERROR_STOP=1 -At -F'|' -U \"\$POSTGRES_USER\" -d \"\$POSTGRES_DB\" -c \"$query\"" | tr -d '\r')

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

if [ "$fail" -ne 0 ]; then
  echo "FAIL: row counts do not match the expected values." >&2
  exit 1
fi
echo "PASS: all 8 tables loaded with the expected row counts."
