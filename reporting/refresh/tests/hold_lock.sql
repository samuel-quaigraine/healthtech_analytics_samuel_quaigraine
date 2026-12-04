-- =====================================================================================
-- File:    reporting/refresh/tests/hold_lock.sql
-- Purpose: Plays a second refresh already in progress: takes the refresh lock and holds it for 15 seconds.
-- Access:  Read-only: takes a lock, changes no data.
-- Run:     by reporting/refresh/tests/run_refresh_tests.sh (step 6), in the background.
-- =====================================================================================

\ir ../lock_key.sql

-- What: takes the same advisory lock the refresh takes, then waits 15 seconds before the session ends.
-- Why:  a refresh started meanwhile must stop with 'REFRESH SKIPPED' and change nothing (ADR 0005).
SELECT pg_advisory_lock(:refresh_lock_key);
SELECT pg_sleep(15);
