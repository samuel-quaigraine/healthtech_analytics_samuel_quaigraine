#!/usr/bin/env bash
# Run every findings profile and check file against the database container and save each
# output to findings/output/<file name without .sql>.txt.
# Order: tables (parents before children), then relationships, then topics.
# Read-only: the files only SELECT. Run from anywhere; needs the db container running
# (./scripts/load_extract.sh).
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p output

areas=(
  specialties departments providers patients encounters diagnoses procedures billing
  relationships
  readmission provider_history specialty_attribution scaled_data
)

ran=0
for area in "${areas[@]}"; do
  for kind in profile checks; do
    f="$area/${area}_${kind}.sql"
    [ -f "$f" ] || continue
    # Skip placeholders with no SQL statement yet (empty or comments only).
    if ! grep -v -E '^\s*(--.*)?$' "$f" | grep -q -v -i -E '^\s*SET search_path'; then
      echo "Skipping $f (no queries yet)"
      continue
    fi
    out="output/${area}_${kind}.txt"
    echo "Running $f -> findings/$out"
    docker compose exec -T db sh -c \
      'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < "$f" > "$out"
    ran=$((ran + 1))
  done
done
echo "Done: $ran file(s) run."
