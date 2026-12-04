-- =====================================================================================
-- File:    reporting/refresh/lock_key.sql
-- Purpose: Defines, in one place, the advisory lock key every build and refresh run takes.
-- Access:  Read-only: sets a psql variable, runs no SQL.
-- Run:     included with \ir by reporting/build_all.sql, refresh/refresh.sql, refresh/mark_failed.sql and
--          refresh/tests/hold_lock.sql.
-- =====================================================================================

-- What: the lock key, as an SQL expression: a number derived from a fixed name.
-- Why:  two runs must never load at the same time (ADR 0005); every script must use the same key to see each other.
\set refresh_lock_key 'hashtext(''healthtech_reporting_refresh'')'
