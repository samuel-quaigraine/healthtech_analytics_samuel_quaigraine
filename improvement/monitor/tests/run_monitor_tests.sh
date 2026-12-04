#!/usr/bin/env bash
# Tests the trust monitor on a throwaway copy of healthtech_1x: first a normal night (everything GREEN), then
# one problem at a time, each of which must turn its own check RED and make monitor.sh exit 2. After each
# problem, a nightly refresh must put it right again. Real databases and source/ are never changed.
#
#   improvement/monitor/tests/run_monitor_tests.sh > improvement/results/monitor_tests.txt 2>&1
#
# Requires healthtech_1x to be built and refreshed (reporting/build_all.sql, reporting/refresh/refresh.sh).
set -euo pipefail
cd "$(dirname "$0")/../../.."
export MSYS_NO_PATHCONV=1

TEST_DB=healthtech_monitor_test
NOW=2026-09-01            # the "morning after" the extract's last day, so freshness is normal
failures=0
out="$(mktemp)"

step() { echo; echo "================ $* ================"; }
expect() { echo "$1  $2"; [ "$1" = PASS ] || failures=$((failures + 1)); }
monitor() {  # monitor [--now D]; leaves the table in $out and the exit code in $code
  code=0; improvement/monitor/monitor.sh $TEST_DB "$@" > "$out" 2>&1 || code=$?
  grep -E "^ (M-|OVERALL)" "$out" | cut -d'|' -f1-4
}
status_of() { tr -d '\r' < "$out" | awk -F'|' -v id="$1" '{gsub(/ /, "", $1)} $1 == id {gsub(/ /, "", $2); print $2}'; }
check() {  # check <check id> <expected status> <expected exit code> <label>
  local got; got=$(status_of "$1")
  if [ "$got" = "$2" ] && [ "$code" = "$3" ]; then expect PASS "$4: $1 is $got, exit $code"
  else expect FAIL "$4: $1 is '$got' (wanted $2), exit $code (wanted $3)"; fi
}
scenario() { DB=$TEST_DB ./scripts/psql.sh improvement/monitor/tests/scenario.sql -q -v scenario="$1" > /dev/null || exit 1; }
nightly() { reporting/refresh/refresh.sh $TEST_DB nightly --as-of $NOW > /dev/null 2>&1 || expect FAIL "nightly refresh failed"; }

step "0. Copy healthtech_1x to $TEST_DB; run a normal nightly as of $NOW"
docker compose exec -T db sh -c "psql -X -q -U \"\$POSTGRES_USER\" -d postgres -c 'DROP DATABASE IF EXISTS $TEST_DB' -c 'CREATE DATABASE $TEST_DB TEMPLATE healthtech_1x'" || exit 1
nightly

step "1. A normal morning: everything GREEN, exit 0"
monitor --now $NOW
check OVERALL GREEN 0 "normal morning"
quiet_lines=$(improvement/monitor/monitor.sh $TEST_DB --now $NOW --quiet | wc -l)
[ "$quiet_lines" -eq 0 ] && expect PASS "--quiet prints nothing when GREEN (cron sends no email)" \
                         || expect FAIL "--quiet printed $quiet_lines lines although GREEN"

step "2. Two nights missed: the last success is 3 days old"
monitor --now 2026-09-04
check M-03 RED 2 "stale data"

step "3. Last night's refresh failed"
scenario failed_run
monitor --now $NOW
check M-01 RED 2 "failed refresh"
nightly; monitor --now $NOW
check OVERALL GREEN 0 "after a successful rerun"

step "4. A refresh has been 'running' for two hours"
scenario stuck_run
monitor --now $NOW
check M-02 RED 2 "stuck refresh"
nightly; monitor --now $NOW
check OVERALL GREEN 0 "after the next run closed the stuck row"

step "5. A pre-computed table no longer matches the detail"
scenario break_summary
monitor --now $NOW
check M-06 RED 2 "summary out of step"
nightly; monitor --now $NOW
check OVERALL GREEN 0 "after the refresh rebuilt the summaries"

step "6. The refresh suddenly takes far longer than usual"
scenario fast_history
nightly; monitor --now $NOW
check M-05 RED 2 "slow refresh"
scenario clear_fast_history
monitor --now $NOW
check OVERALL GREEN 0 "after the fake history is removed"

step "7. A source starts sending empty visits (300 in the last week)"
scenario add_empty_visits
nightly; monitor --now $NOW
check M-08 RED 2 "jump in empty visits"

step "8. Two of the three hospitals stop sending visits for a week"
scenario drop_two_hospitals
nightly; monitor --now $NOW
check M-07 RED 2 "visit volume drop"

step "9. Quiet mode prints when there is a problem (an email is sent)"
# monitor.sh exits 2 here (RED, as intended); "|| true" keeps pipefail from stopping the test, which counts lines.
quiet_lines=$( { improvement/monitor/monitor.sh $TEST_DB --now $NOW --quiet || true; } | wc -l)
[ "$quiet_lines" -gt 0 ] && expect PASS "--quiet still prints when RED ($quiet_lines lines)" \
                         || expect FAIL "--quiet printed nothing although the status is RED"

step "Drop $TEST_DB"
docker compose exec -T db sh -c "psql -X -q -U \"\$POSTGRES_USER\" -d postgres -c 'DROP DATABASE $TEST_DB'"
rm -f "$out"

echo
if [ $failures -eq 0 ]; then echo "ALL MONITOR TESTS PASSED"; else echo "$failures MONITOR TEST(S) FAILED"; fi
exit $failures
