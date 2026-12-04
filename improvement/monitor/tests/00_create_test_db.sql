-- =====================================================================================
-- File:    improvement/monitor/tests/00_create_test_db.sql
-- Purpose: Makes a throwaway copy of healthtech_1x (reporting layer included) called healthtech_monitor_test.
-- Access:  Creates / drops the database healthtech_monitor_test only; healthtech_1x is only read (the template).
-- Run:     by improvement/monitor/tests/run_monitor_tests.sh (connected to the maintenance database postgres).
-- =====================================================================================

-- What: removes the test database left by an earlier run, if any.
-- Why:  every test starts from a fresh copy.
DROP DATABASE IF EXISTS healthtech_monitor_test;

-- What: copies healthtech_1x, data and reporting layer included, into the test database.
-- Why:  the scenarios break the copy on purpose; the real databases are never touched.
CREATE DATABASE healthtech_monitor_test TEMPLATE healthtech_1x;
