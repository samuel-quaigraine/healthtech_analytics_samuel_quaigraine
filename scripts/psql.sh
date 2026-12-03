#!/usr/bin/env bash
# Run SQL inside the database container, the same way every time.
#
#   scripts/psql.sh                      open an interactive psql
#   scripts/psql.sh path/to/file.sql     run a file (with -X -v ON_ERROR_STOP=1)
#   scripts/psql.sh file.sql [psql args] extra arguments are passed to psql
#   DB=healthtech_4x scripts/psql.sh ...  run against another database (default: $POSTGRES_DB)
#
# The repo is mounted read-only at /work in the container, so any file in the repo works.
# psql runs in the file's folder, so \i and \copy paths relative to the file work.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# Stop Git Bash on Windows from rewriting container paths into Windows paths.
export MSYS_NO_PATHCONV=1

if [ $# -eq 0 ]; then
  cd "$root"
  exec docker compose exec -e DB="${DB:-}" db sh -c 'psql -U "$POSTGRES_USER" -d "${DB:-$POSTGRES_DB}"'
fi

file="$1"
shift
if [ ! -f "$file" ]; then
  echo "ERROR: file not found: $file" >&2
  exit 1
fi

abs="$(cd "$(dirname "$file")" && pwd)/$(basename "$file")"
rel="${abs#"$root"/}"
if [ "$rel" = "$abs" ]; then
  echo "ERROR: $file is outside the repository, so the container can't see it" >&2
  exit 1
fi

cd "$root"
exec docker compose exec -T -e DB="${DB:-}" -w "/work/$(dirname "$rel")" db \
  sh -c 'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "${DB:-$POSTGRES_DB}" -f "$0" "$@"' \
  "$(basename "$rel")" "$@"
