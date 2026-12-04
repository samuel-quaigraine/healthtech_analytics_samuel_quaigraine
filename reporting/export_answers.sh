#!/usr/bin/env bash
# Save the answers of the four questions from the reporting layer (not just their timings) as CSV.
#
#   reporting/export_answers.sh            1x, 4x and 12x
#   reporting/export_answers.sh 4x         one scale
#
# Runs each reporting/queries/q*.sql (the pre-computed answers) and each reporting/queries/from_fact/q*.sql
# (the same questions computed from the fact table and bridges) against healthtech_<scale>, and writes
# reporting/results/<scale>/<query>.csv and reporting/results/<scale>/from_fact/<query>.csv. Then it compares
# each pair byte for byte and stops with exit 1 if any pair differs. Read-only: the queries only SELECT.
# The benchmark harness sends results to /dev/null by design (it measures time); this script keeps the
# answers. The twin of baseline/export_answers.sh, so the two sets of answers can be compared file by file.
set -euo pipefail

cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1

scales=("$@")
[ ${#scales[@]} -gt 0 ] || scales=(1x 4x 12x)

# Run one query file against healthtech_<scale> and write its result as CSV.
export_csv() {
  local scale="$1" query="$2" out="$3"
  echo "Exporting $out"
  docker compose exec -T -e DB="healthtech_$scale" db \
    sh -c 'psql -X -q --csv -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$DB"' < "$query" > "$out"
}

differ=0
for scale in "${scales[@]}"; do
  out_dir="reporting/results/$scale"
  mkdir -p "$out_dir/from_fact"
  for query in reporting/queries/q*.sql; do
    name="$(basename "$query" .sql)"
    export_csv "$scale" "$query" "$out_dir/$name.csv"
    export_csv "$scale" "reporting/queries/from_fact/$name.sql" "$out_dir/from_fact/$name.csv"
    if cmp -s "$out_dir/$name.csv" "$out_dir/from_fact/$name.csv"; then
      echo "  identical: $name ($scale)"
    else
      echo "ERROR: $name at $scale differs between the pre-computed and the from-fact answer" >&2
      differ=1
    fi
  done
done
[ "$differ" -eq 0 ] || exit 1
echo "Done: every pre-computed answer is byte-identical to its from-fact twin."
