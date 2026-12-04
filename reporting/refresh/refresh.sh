#!/usr/bin/env bash
# Refresh the reporting layer (ADR 0005). Runs reporting/refresh/refresh.sql and, if it fails, marks the
# run 'failed' in reporting.refresh_log (the failed run itself changed nothing: it rolled back).
#
#   reporting/refresh/refresh.sh <database> [nightly|weekly_full] [--as-of YYYY-MM-DD] [--days N]
#
#   nightly      (default) reload every patient with a visit admitted in the last N days (default 31)
#                or still open; run the provider change check
#   weekly_full  reload every patient; run the provider change check (never rebuilds history)
#   --as-of      the run date the window counts back from (default: today); for catching up after
#                missed nights, prefer a wider --days
#
# Examples:
#   reporting/refresh/refresh.sh healthtech_1x
#   reporting/refresh/refresh.sh healthtech_12x weekly_full
#   reporting/refresh/refresh.sh healthtech_1x nightly --days 45      # after two missed weeks
#
# Exit code: 0 = refreshed, or skipped because another run holds the lock; non-zero = failed.
set -euo pipefail

cd "$(dirname "$0")/../.."

if [ $# -lt 1 ]; then
  sed -n '2,20p' "$0" >&2
  exit 2
fi
db="$1"; shift
mode="nightly"
if [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; then
  mode="$1"; shift
fi
as_of=""
days=31
while [ $# -gt 0 ]; do
  case "$1" in
    --as-of|--days)
      [ $# -ge 2 ] || { echo "ERROR: $1 needs a value" >&2; exit 2; }
      if [ "$1" = --as-of ]; then as_of="$2"; else days="$2"; fi
      shift 2 ;;
    *) echo "ERROR: unknown option $1" >&2; exit 2 ;;
  esac
done
case "$mode" in
  nightly|weekly_full) ;;
  *) echo "ERROR: mode must be nightly or weekly_full" >&2; exit 2 ;;
esac
case "$days" in
  ''|*[!0-9]*) echo "ERROR: --days must be a whole number" >&2; exit 2 ;;
esac

echo "== $(date '+%Y-%m-%d %H:%M:%S') refresh $mode on $db (as of: ${as_of:-today}, window: $days days)"
status=0
DB="$db" ./scripts/psql.sh reporting/refresh/refresh.sql -v mode="$mode" -v as_of="$as_of" -v days="$days" || status=$?

if [ $status -ne 0 ]; then
  echo "== $(date '+%Y-%m-%d %H:%M:%S') REFRESH FAILED (exit $status): rolled back, readers still see the previous data" >&2
  DB="$db" ./scripts/psql.sh reporting/refresh/mark_failed.sql >&2 || echo "ERROR: could not mark the run failed" >&2
  exit $status
fi
echo "== $(date '+%Y-%m-%d %H:%M:%S') refresh finished"
