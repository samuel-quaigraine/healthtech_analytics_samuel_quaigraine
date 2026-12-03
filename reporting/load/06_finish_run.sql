-- =====================================================================================
-- File:    reporting/load/06_finish_run.sql
-- Purpose: Marks the run as successful in refresh_log and refreshes the planner's statistics.
-- Access:  WRITES reporting.refresh_log; ANALYZE reads the reporting tables.
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
--          (needs :run_id from 00_start_run.sql).
-- =====================================================================================

-- What: closes this run's refresh_log row: finish time, success, and how many visits are in the fact.
-- Why:  "data as of" on every report comes from the last successful run (ADR 0005).
UPDATE reporting.refresh_log
SET finished_at = clock_timestamp(),
    status      = 'success',
    fact_rows   = (SELECT count(*) FROM reporting.fact_encounter),
    message     = 'full build from clinical'
WHERE run_id = :run_id;

-- What: collects fresh statistics (row counts, value spreads) on every reporting table.
-- Why:  PostgreSQL's planner chooses how to run a query from these; stale ones give slow plans (ADR 0005).
ANALYZE reporting.dim_date, reporting.dim_specialty, reporting.dim_department, reporting.dim_provider,
        reporting.dim_patient, reporting.dim_diagnosis, reporting.dim_procedure, reporting.fact_encounter,
        reporting.bridge_encounter_diagnosis, reporting.bridge_encounter_procedure,
        reporting.refresh_log, reporting.quality_log, reporting.patient_merge_log;
