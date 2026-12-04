#!/usr/bin/env bash
# Save the answers of the four questions from the reporting layer (not just their timings) as CSV.
#
#   reporting/export_answers.sh            1x, 4x and 12x
#   reporting/export_answers.sh 4x         one scale
#
# Runs each reporting/queries/q*.sql against healthtech_<scale> and writes the result to
# reporting/results/<scale>/<query>.csv. Read-only: the queries only SELECT. The benchmark harness sends
# results to /dev/null by design (it measures time); this script keeps the answers. The twin of
# baseline/export_answers.sh, so the two sets of answers can be compared file by file.
set -euo pipefail

cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1

scales=("$@")
[ ${#scales[@]} -gt 0 ] || scales=(1x 4x 12x)

for scale in "${scales[@]}"; do
  out_dir="reporting/results/$scale"
  mkdir -p "$out_dir"
  for query in reporting/queries/q*.sql; do
    name="$(basename "$query" .sql)"
    echo "Exporting $out_dir/$name.csv"
    docker compose exec -T -e DB="healthtech_$scale" db \
      sh -c 'psql -X -q --csv -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$DB"' < "$query" > "$out_dir/$name.csv"
  done
done
echo "Done."
