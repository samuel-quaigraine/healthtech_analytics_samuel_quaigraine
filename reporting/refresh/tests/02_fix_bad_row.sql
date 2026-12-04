-- =====================================================================================
-- File:    reporting/refresh/tests/02_fix_bad_row.sql
-- Purpose: Plays the source owners correcting the bad record: removes the diagnosis with code 'BAD'.
-- Access:  WRITES the clinical tables of healthtech_refresh_test ONLY (refuses any other database).
-- Run:     by reporting/refresh/tests/run_refresh_tests.sh, after the failed refresh.
-- =====================================================================================

\set ON_ERROR_STOP 1

-- What: stops with an error unless this is the test database.
-- Why:  this file changes data; it must never run against a real database.
SELECT ('REFUSING: this is not the test database but ' || current_database())::integer
WHERE current_database() <> 'healthtech_refresh_test';

-- What: stops with an error unless exactly one test ID is recorded under the name 'diag_bad'.
-- Why:  with no match the delete below would remove nothing and the test would go on as if fixed.
DO $$
BEGIN
    IF (SELECT count(*) FROM public.refresh_test_ids WHERE name = 'diag_bad') <> 1 THEN
        RAISE EXCEPTION 'expected exactly one diag_bad row in public.refresh_test_ids';
    END IF;
END $$;

-- What: deletes the bad diagnosis row.
-- Why:  after the fix, the same refresh command must succeed (recovery step 1 in ADR 0005).
DELETE FROM clinical.diagnoses
WHERE diagnosis_id = (SELECT id FROM public.refresh_test_ids WHERE name = 'diag_bad');
