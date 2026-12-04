-- =====================================================================================
-- File:    improvement/monitor/tests/99_drop_test_db.sql
-- Purpose: Removes the throwaway database healthtech_monitor_test after the tests.
-- Access:  Drops the database healthtech_monitor_test only.
-- Run:     by improvement/monitor/tests/run_monitor_tests.sh (connected to the maintenance database postgres).
-- =====================================================================================

-- What: drops the test database.
-- Why:  it was only a copy for breaking things on purpose; nothing in it is needed afterwards.
DROP DATABASE healthtech_monitor_test;
