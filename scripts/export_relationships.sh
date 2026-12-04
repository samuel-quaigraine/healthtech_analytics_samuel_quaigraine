#!/usr/bin/env bash
# Export the relationship CSVs: runs each "-- Export: <name>.csv" block of
# findings/relationships/relationships_exports.sql inside the database container and
# saves its CSV output to findings/relationships/exports/<name>.csv on the host.
#
#   scripts/export_relationships.sh
#
# Read-only: every block is a COPY (SELECT ...) TO STDOUT. It reads the default database
# (POSTGRES_DB in .env), which holds the 1x sample, so the committed CSVs are 1x.
# Exports hold IDs and aggregates only, never patient or staff names.
# Needs the db container running.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

sql_file="findings/relationships/relationships_exports.sql"
out_dir="findings/relationships/exports"
mkdir -p "$out_dir"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Split the SQL file into one file per export block, named after the CSV it produces.
awk -v dir="$work" '
  /^-- Export: [A-Za-z0-9_]+\.csv[[:space:]]*$/ { sub(/\r$/, ""); name = $3; print name > (dir "/_order"); next }
  name != ""                                    { print > (dir "/" name ".sql") }
' "$sql_file"

if [ ! -s "$work/_order" ]; then
  echo "ERROR: no '-- Export: <name>.csv' blocks found in $sql_file" >&2
  exit 1
fi

while read -r name; do
  echo "Exporting $out_dir/$name"
  { echo "SET search_path TO clinical, public;"; cat "$work/$name.sql"; } |
    docker compose exec -T db sh -c \
      'psql -X -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > "$out_dir/$name"
done < "$work/_order"

echo "Done: $(wc -l < "$work/_order") CSV file(s) in $out_dir"
