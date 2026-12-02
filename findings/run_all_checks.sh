#!/usr/bin/env bash
# Run every findings checks.sql and save output to findings/output/<name>.txt
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p output
for f in */checks.sql */recoverability.sql; do
  name=$(dirname "$f")
  echo "Running $f"
  psql -X -v ON_ERROR_STOP=1 -f "$f" > "output/$name.txt"
done
