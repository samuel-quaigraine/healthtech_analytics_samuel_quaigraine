-- =====================================================================================
-- File:    reporting/load/08_finish_run.sql
-- Purpose: Marks the run as successful in refresh_log and refreshes the planner's statistics.
-- Access:  WRITES reporting.refresh_log; ANALYZE reads the reporting tables.
-- Run:     through reporting/build_all.sql or reporting/refresh/refresh.sql (needs :run_id and the
--          scope tables). Runs inside the run's transaction: if the COMMIT never happens, the row stays
--          'running' and refresh.sh marks it 'failed'.
-- =====================================================================================

-- What: closes this run's refresh_log row: finish time, success, how many patients were reloaded and
--       how many visits were inserted.
-- Why:  "data as of" on every report comes from the last successful run; the counts show how much a
--       nightly run actually touched (ADR 0005).
UPDATE reporting.refresh_log
SET finished_at       = clock_timestamp(),
    status            = 'success',
    patients_reloaded = (SELECT count(*) FROM scope_patients),
    visits_reloaded   = (SELECT count(*) FROM reporting.fact_encounter
                         WHERE encounter_id IN (SELECT encounter_id FROM scope_encounters)),
    message           = CASE WHEN :'window_start' = '' THEN 'whole history reloaded'
                             ELSE 'visits of patients touched since ' || :'window_start' || ' reloaded' END
WHERE run_id = :run_id;

-- What: collects fresh statistics (row counts, value spreads) on every reporting table.
-- Why:  PostgreSQL's planner chooses how to run a query from these; stale ones give slow plans (ADR 0005).
ANALYZE reporting.dim_date, reporting.dim_specialty, reporting.dim_department, reporting.dim_provider,
        reporting.dim_patient, reporting.dim_diagnosis, reporting.dim_procedure, reporting.fact_encounter,
        reporting.bridge_encounter_diagnosis, reporting.bridge_encounter_procedure,
        reporting.refresh_log, reporting.quality_log, reporting.patient_merge_log,
        reporting.agg_monthly_workload, reporting.agg_condition_treatment_pairs,
        reporting.readmission_index_stay, reporting.agg_monthly_revenue;
