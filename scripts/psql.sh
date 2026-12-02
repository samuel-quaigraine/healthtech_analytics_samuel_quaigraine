#!/usr/bin/env bash
# Run SQL inside the database container, the same way every time.
#
#   scripts/psql.sh                      open an interactive psql
#   scripts/psql.sh path/to/file.sql     run a file (with -X -v ON_ERROR_STOP=1)
#   scripts/psql.sh file.sql [psql args] extra arguments are passed to psql
#
# The file must live in a folder mounted into the container: findings/, baseline/,
# experiments/, reporting/, benchmarks/ (under /work/) or source/ (at /source).
# psql runs in the file's folder, so \i and \copy paths relative to the file work.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# Stop Git Bash on Windows from rewriting container paths into Windows paths.
export MSYS_NO_PATHCONV=1

if [ $# -eq 0 ]; then
  cd "$root"
  exec docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
fi

file="$1"
shift
if [ ! -f "$file" ]; then
  echo "ERROR: file not found: $file" >&2
  exit 1
fi

abs="$(cd "$(dirname "$file")" && pwd)/$(basename "$file")"
rel="${abs#"$root"/}"
case "$rel" in
  findings/*|baseline/*|experiments/*|reporting/*|benchmarks/*) target="/work/$rel" ;;
  source/*) target="/$rel" ;;
  *)
    echo "ERROR: $file is not under a folder mounted in the container" >&2
    echo "       (findings/, baseline/, experiments/, reporting/, benchmarks/, source/)" >&2
    exit 1
    ;;
esac

cd "$root"
exec docker compose exec -T -w "$(dirname "$target")" db \
  sh -c 'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -f "$0" "$@"' \
  "$(basename "$target")" "$@"
