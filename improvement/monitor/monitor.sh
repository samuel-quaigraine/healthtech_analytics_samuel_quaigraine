#!/usr/bin/env bash
# "Can I trust today's numbers?" Runs improvement/monitor/health_check.sql on a reporting database, prints the
# GREEN / AMBER / RED table, and exits with the overall status so cron can alert someone.
#
#   improvement/monitor/monitor.sh <database> [--now YYYY-MM-DD] [--quiet]
#
#   --now     the date to count freshness from (default: today)
#   --quiet   print nothing when everything is GREEN (for cron: an email arrives only when there's a problem)
#
# Exit code: 0 = GREEN, 1 = AMBER, 2 = RED, 3 = the check itself could not run.
#
# Examples:
#   improvement/monitor/monitor.sh healthtech_1x
#   cron, every morning after the nightly refresh, mailing the output only on AMBER or RED:
#     30 6 * * *  cd /opt/healthtech && improvement/monitor/monitor.sh healthtech --quiet
set -uo pipefail

cd "$(dirname "$0")/../.."

if [ $# -lt 1 ]; then
  sed -n '2,16p' "$0" >&2
  exit 3
fi
db="$1"; shift
now=""
quiet=0
while [ $# -gt 0 ]; do
  case "$1" in
    --now)   [ $# -ge 2 ] || { echo "ERROR: --now needs a date" >&2; exit 3; }
             now="$2"; shift 2 ;;
    --quiet) quiet=1; shift ;;
    *) echo "ERROR: unknown option $1" >&2; exit 3 ;;
  esac
done

if ! output=$(DB="$db" ./scripts/psql.sh improvement/monitor/health_check.sql -q -v now="$now" 2>&1); then
  echo "HEALTH CHECK COULD NOT RUN on $db:" >&2
  echo "$output" >&2
  exit 3
fi

overall=$(echo "$output" | tr -d '\r' | awk -F'|' '$1 ~ /OVERALL/ {gsub(/ /, "", $2); print $2}')
case "$overall" in
  GREEN) code=0 ;;
  AMBER) code=1 ;;
  RED)   code=2 ;;
  *)     echo "HEALTH CHECK gave no overall status on $db:" >&2; echo "$output" >&2; exit 3 ;;
esac

if [ $quiet -eq 0 ] || [ $code -ne 0 ]; then
  echo "== Report health on $db: $overall ($(date '+%Y-%m-%d %H:%M'))"
  echo "$output"
fi
exit $code
