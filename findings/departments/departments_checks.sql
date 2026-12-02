-- Data quality checks: clinical.departments
-- Read-only. Each check returns a count, and a sample of offending rows where useful.
SET search_path TO clinical, public;

-- 1. Row count and primary key uniqueness
-- 2. Blank / NULL values per column
-- 3. Duplicate rows (ignoring the primary key)
-- 4. Invalid or inconsistent values
-- TODO: table-specific checks
