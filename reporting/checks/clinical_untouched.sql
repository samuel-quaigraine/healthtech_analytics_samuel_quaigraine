-- =====================================================================================
-- File:    reporting/checks/clinical_untouched.sql
-- Purpose: Shows that the clinical schema still holds only what source/schema.sql creates: its tables,
--          one primary key each, and no other index, constraint or trigger.
-- Access:  Read-only (SELECT on the system catalogue).
-- Run:     DB=healthtech_1x ./scripts/psql.sh reporting/checks/clinical_untouched.sql > reporting/results/1x/clinical_untouched.txt
-- Rule:    source/schema.sql creates every table with a PRIMARY KEY and states "No indexes beyond the
--          primary keys. No foreign keys." So primary keys and indexes must each equal the number of
--          tables, and other constraints and triggers must be zero. The verdict column applies that rule.
-- =====================================================================================

-- What: counts the clinical tables, their indexes, constraints and triggers, and judges them against the rule.
-- Why:  constraint 2 of the brief: the reporting work must never add anything to the clinical schema.
WITH counts AS (
    SELECT (SELECT count(*) FROM pg_tables WHERE schemaname = 'clinical')                   AS tables,
           (SELECT count(*) FROM pg_indexes WHERE schemaname = 'clinical')                  AS indexes,
           (SELECT count(*) FROM pg_constraint c JOIN pg_namespace n ON n.oid = c.connamespace
             WHERE n.nspname = 'clinical' AND c.contype = 'p')                              AS primary_keys,
           (SELECT count(*) FROM pg_constraint c JOIN pg_namespace n ON n.oid = c.connamespace
             WHERE n.nspname = 'clinical' AND c.contype <> 'p'
               AND c.conrelid <> 0)                                                          AS other_constraints,
           (SELECT count(*) FROM pg_trigger t JOIN pg_class r ON r.oid = t.tgrelid
             JOIN pg_namespace n ON n.oid = r.relnamespace
             WHERE n.nspname = 'clinical' AND NOT t.tgisinternal)                            AS triggers
)
SELECT current_database() AS database,
       tables, primary_keys, indexes, other_constraints, triggers,
       CASE WHEN primary_keys = tables AND indexes = tables
             AND other_constraints = 0 AND triggers = 0
            THEN 'PASS' ELSE 'FAIL' END AS verdict
FROM counts;
