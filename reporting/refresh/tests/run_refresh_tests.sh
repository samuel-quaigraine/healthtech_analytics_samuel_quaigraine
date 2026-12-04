#!/usr/bin/env bash
# Tests the refresh (ADR 0005) on a throwaway copy of healthtech_1x whose data is changed to simulate a
# night of new and corrected records. Real databases and source/ are never changed.
#
#   reporting/refresh/tests/run_refresh_tests.sh > reporting/results/refresh_tests.txt 2>&1
#
# Steps:
#   1  copy healthtech_1x (reporting layer already built) to healthtech_refresh_test
#   2  simulate the night's changes, including one bad diagnosis code
#   3  nightly refresh -> must FAIL, roll back (fingerprints unchanged) and be logged as failed
#   4  fix the bad row; nightly refresh -> must succeed; scenario tests T-01..T-09; reconciliation checks
#   5  nightly refresh again -> fingerprints unchanged (idempotent); 5b a run left 'running' is closed
#   6  a second refresh while another session holds the lock -> must stop without changing anything
#   7  weekly rebuild -> the old-visit correction appears; reconciliation checks
#   8  drop the test database
# Requires healthtech_1x loaded, built and refreshed first:
#   ./scripts/load_extract.sh --scale 1
#   DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
#   reporting/refresh/refresh.sh healthtech_1x nightly
set -euo pipefail
cd "$(dirname "$0")/../../.."
# Git Bash on Windows rewrites arguments that look like paths (/work/...); turn that off there only.
case "$(uname -s)" in MINGW*|MSYS*) export MSYS_NO_PATHCONV=1 ;; esac

TEST_DB=healthtech_refresh_test
tmp="$(mktemp -d)"
failures=0

step() { echo; echo "================ $* ================"; }
fingerprint() { DB=$TEST_DB ./scripts/psql.sh reporting/refresh/tests/fingerprint.sql > "$tmp/$1.txt"; }
same() {  # same <a> <b> <label>
  if diff -q "$tmp/$1.txt" "$tmp/$2.txt" > /dev/null; then echo "PASS  $3"; else echo "FAIL  $3"; failures=$((failures + 1)); diff "$tmp/$1.txt" "$tmp/$2.txt" || true; fi
}
expect() {  # expect <PASS|FAIL> <label> (records a test result)
  echo "$1  $2"; [ "$1" = PASS ] || failures=$((failures + 1))
}
sql() {  # sql <statement>: runs one statement on the test database; the SQL goes in on stdin, so quotes are safe
  printf '%s\n' "$1" | docker compose exec -T db sh -c "psql -X -At -v ON_ERROR_STOP=1 -U \"\$POSTGRES_USER\" -d $TEST_DB -f -"
}
reconcile() {  # the 'self' checks of the verification: everything in clinical is in reporting or the log
  DB=$TEST_DB ./scripts/psql.sh reporting/checks/verify_all.sql > "$tmp/verify.txt"
  grep -E "^ V-" "$tmp/verify.txt" | grep -v "n/a" || true     # grep exits 1 on no match; the counts below judge
  n_pass=$(grep -c "| PASS" "$tmp/verify.txt" || true); n_fail=$(grep -c "| FAIL" "$tmp/verify.txt" || true)
  n_judged=$(grep -E "^ V-" "$tmp/verify.txt" | grep -vc "n/a" || true)
  if [ "$n_judged" -gt 0 ] && [ "$n_pass" -eq "$n_judged" ] && [ "$n_fail" -eq 0 ]; then
    expect PASS "reconciliation: $n_pass of $n_judged 'self' checks pass ($1)"
  else expect FAIL "reconciliation ($1): $n_pass pass, $n_fail fail of $n_judged judged"; fi
}
scenario() {  # scenario <stage>
  DB=$TEST_DB ./scripts/psql.sh reporting/refresh/tests/03_check_scenario.sql -v stage="$1" | tee "$tmp/scenario.txt"
  n_fail=$(grep -c "| FAIL" "$tmp/scenario.txt" || true)
  [ "$n_fail" -eq 0 ] && expect PASS "scenario tests ($1)" || expect FAIL "scenario tests ($1): $n_fail failed"
}

step "1. Copy healthtech_1x to $TEST_DB"
DB=postgres ./scripts/psql.sh reporting/refresh/tests/00_create_test_db.sql || exit 1
fingerprint before_changes

step "2. Simulate the night's changes (with one bad diagnosis code)"
DB=$TEST_DB ./scripts/psql.sh reporting/refresh/tests/01_simulate_changes.sql || exit 1

step "3. Nightly refresh with the bad row: must fail and change nothing"
rc=0; reporting/refresh/refresh.sh $TEST_DB nightly || rc=$?     # expected to fail
if [ $rc -eq 0 ]; then expect FAIL "refresh with a bad code should have failed"
else expect PASS "refresh failed on the bad code (exit $rc)"; fi
fingerprint after_failed
same before_changes after_failed "failed refresh rolled back: every fingerprint unchanged"
last=$(sql "SELECT status FROM reporting.refresh_log ORDER BY run_id DESC LIMIT 1")
[ "$last" = failed ] && expect PASS "failed run recorded in refresh_log (status '$last')" \
                     || expect FAIL "failed run not recorded (status '$last')"

step "4. Fix the bad row; nightly refresh must succeed"
DB=$TEST_DB ./scripts/psql.sh reporting/refresh/tests/02_fix_bad_row.sql || exit 1
reporting/refresh/refresh.sh $TEST_DB nightly && expect PASS "nightly refresh after the fix succeeded" \
                                             || expect FAIL "nightly refresh after the fix failed"
fingerprint after_nightly
scenario after_nightly
reconcile "after nightly"

step "5. Same nightly again: nothing may change (idempotent)"
reporting/refresh/refresh.sh $TEST_DB nightly > /dev/null || expect FAIL "second nightly failed"
fingerprint after_second_nightly
same after_nightly after_second_nightly "second nightly on the same data: every fingerprint unchanged"

step "5b. A run left 'running' by a killed process is closed by the next run"
stuck=$(sql "INSERT INTO reporting.refresh_log (run_type, as_of, started_at, status) VALUES ('nightly', current_date, clock_timestamp(), 'running') RETURNING run_id" | head -1)
reporting/refresh/refresh.sh $TEST_DB nightly > /dev/null || expect FAIL "nightly after a stuck run failed"
stuck_status=$(sql "SELECT status FROM reporting.refresh_log WHERE run_id = $stuck")
[ "$stuck_status" = failed ] && expect PASS "stuck run $stuck marked 'failed' by the next run" \
                             || expect FAIL "stuck run $stuck still '$stuck_status'"

step "6. Refresh while another session holds the lock: must stop, change nothing"
runs_before=$(sql "SELECT count(*) FROM reporting.refresh_log")
DB=$TEST_DB ./scripts/psql.sh reporting/refresh/tests/hold_lock.sql > /dev/null &
holder=$!
tries=0     # wait up to 30 x 1 s for the background session to hold the lock
until [ "$(sql "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND granted")" -ge 1 ]; do
  tries=$((tries + 1))
  if [ $tries -ge 30 ]; then echo "ERROR: the lock holder did not take the lock within 30 s" >&2; exit 1; fi
  sql "SELECT pg_sleep(1)" > /dev/null
done
reporting/refresh/refresh.sh $TEST_DB nightly | tee "$tmp/locked.txt"
grep -q "REFRESH SKIPPED" "$tmp/locked.txt" && expect PASS "second run stopped: lock held by another session" \
                                            || expect FAIL "second run did not stop on the lock"
runs_after=$(sql "SELECT count(*) FROM reporting.refresh_log")
[ "$runs_before" = "$runs_after" ] && expect PASS "skipped run wrote nothing ($runs_after runs in refresh_log)" \
                                   || expect FAIL "skipped run changed refresh_log ($runs_before -> $runs_after)"
wait $holder

step "7. Weekly rebuild: the correction to the old visit appears"
reporting/refresh/refresh.sh $TEST_DB weekly_full && expect PASS "weekly rebuild succeeded" \
                                                  || expect FAIL "weekly rebuild failed"
scenario after_weekly
reconcile "after weekly"

step "Refresh log of the test database"
docker compose exec -T db sh -c "psql -X -U \"\$POSTGRES_USER\" -d $TEST_DB -c \"SELECT run_id, run_type, as_of, window_start, data_through, status, patients_reloaded, visits_reloaded, round(extract(epoch FROM finished_at - started_at)::numeric, 1) AS seconds FROM reporting.refresh_log ORDER BY run_id\""

step "8. Drop $TEST_DB"
docker compose exec -T db sh -c "psql -X -q -U \"\$POSTGRES_USER\" -d postgres -c 'DROP DATABASE $TEST_DB'"
rm -rf "$tmp"

echo
if [ $failures -eq 0 ]; then echo "ALL REFRESH TESTS PASSED"; else echo "$failures REFRESH TEST(S) FAILED"; fi
exit $failures
