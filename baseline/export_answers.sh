#!/usr/bin/env bash
# Save the answers of the four baseline questions (not just their timings) as CSV.
#
#   baseline/export_answers.sh            4x and 12x
#   baseline/export_answers.sh 4x         one scale
#
# Runs each baseline/queries/q*.sql against schema clinical in healthtech_<scale> and writes the result
# to baseline/results/<scale>/<query>.csv. Read-only: the queries only SELECT. The benchmark harness
# sends results to /dev/null by design (it measures time); this script keeps the answers.
set -euo pipefail

cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1

scales=("$@")
[ ${#scales[@]} -gt 0 ] || scales=(4x 12x)

for scale in "${scales[@]}"; do
  out_dir="baseline/results/$scale"
  mkdir -p "$out_dir"
  for query in baseline/queries/q*.sql; do
    name="$(basename "$query" .sql)"
    echo "Exporting $out_dir/$name.csv"
    { echo "SET search_path TO clinical, public;"; cat "$query"; } |
      docker compose exec -T -e DB="healthtech_$scale" db \
        sh -c 'psql -X -q --csv -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$DB"' > "$out_dir/$name.csv"
  done
done
echo "Done."
