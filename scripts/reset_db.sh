#!/usr/bin/env bash
# Stop the database container and delete its data volume.
set -euo pipefail

cd "$(dirname "$0")/.."

read -r -p "This stops healthtech-db and DELETES its data volume. Continue? [y/N] " answer
case "$answer" in
  y|Y) ;;
  *) echo "Aborted. Nothing changed."; exit 0 ;;
esac

docker compose down -v

echo
echo "Database removed. Reload with: ./scripts/load_extract.sh"
