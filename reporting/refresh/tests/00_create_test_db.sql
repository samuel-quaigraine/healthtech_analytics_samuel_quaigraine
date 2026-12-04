-- =====================================================================================
-- File:    reporting/refresh/tests/00_create_test_db.sql
-- Purpose: Makes a throwaway copy of healthtech_1x (with its reporting layer already built) called
--          healthtech_refresh_test, so the refresh can be tested on data that changes.
-- Access:  Creates / drops the database healthtech_refresh_test only. healthtech_1x is only read (used as
--          the template); no real clinical schema is ever changed.
-- Run:     by reporting/refresh/tests/run_refresh_tests.sh (connected to the maintenance database postgres).
-- =====================================================================================

-- What: removes the test database left by an earlier run, if any.
-- Why:  every test starts from a fresh copy.
DROP DATABASE IF EXISTS healthtech_refresh_test;

-- What: copies healthtech_1x, data and reporting layer included, into the test database.
-- Why:  the test changes the copy's data to simulate a night of new and corrected records; the real
--       databases and the files in source/ are never touched.
CREATE DATABASE healthtech_refresh_test TEMPLATE healthtech_1x;
