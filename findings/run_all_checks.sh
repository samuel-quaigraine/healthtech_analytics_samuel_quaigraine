#!/usr/bin/env bash
# Run every findings profile and check file against the database container and save each
# output to findings/output/<file name without .sql>.txt.
# Order: tables (parents before children), then relationships, field reliability, then topics.
# Per area: <area>_profile.sql, then <area>_checks.sql, then any other <area>_*.sql
# (e.g. field_reliability_<table>.sql). Skipped: *_exports.sql (CSV output, see
# scripts/export_relationships.sh) and helper files starting with "_" (included by others).
# Read-only: the files only SELECT. Run from anywhere; needs the db container running
# (./scripts/load_extract.sh).
#
#   DB=healthtech_4x OUT=scaled_data/output/4x ./findings/run_all_checks.sh
# runs every file against another database and writes to findings/<OUT>/ (defaults: $POSTGRES_DB, output).
set -euo pipefail

cd "$(dirname "$0")"
out_dir="${OUT:-output}"
mkdir -p "$out_dir"
export DB="${DB:-}"

areas=(
  specialties departments providers patients encounters diagnoses procedures billing
  relationships
  field_reliability
  readmission provider_history specialty_attribution scaled_data
)

ran=0
for area in "${areas[@]}"; do
  files=()
  for kind in profile checks; do
    [ -f "$area/${area}_${kind}.sql" ] && files+=("$area/${area}_${kind}.sql")
  done
  for f in "$area/${area}_"*.sql; do
    [ -f "$f" ] || continue
    case "$f" in
      *_profile.sql|*_checks.sql|*_exports.sql) continue ;;
    esac
    files+=("$f")
  done

  for f in "${files[@]}"; do
    # Stop on a file with no SQL statement (empty or comments only): every file here must produce output.
    if ! grep -v -E '^\s*(--.*)?$' "$f" | grep -q -v -i -E '^\s*SET search_path'; then
      echo "ERROR: $f has no queries" >&2
      exit 1
    fi
    out="$out_dir/$(basename "$f" .sql).txt"
    echo "Running $f -> findings/$out"
    ../scripts/psql.sh "$f" > "$out"
    ran=$((ran + 1))
  done
done
echo "Done: $ran file(s) run."
