-- =====================================================================================
-- File:    reporting/load/00_start_run.sql
-- Purpose: Opens a row in refresh_log for this run and keeps its run_id for the other load files.
-- Access:  READS clinical (latest admission date); WRITES reporting.refresh_log only.
-- Run:     through reporting/build_all.sql or reporting/refresh/refresh.sql, which set the psql
--          variables run_type, as_of (YYYY-MM-DD) and window_start ('' = whole history).
-- =====================================================================================

-- What: records that a run has started (type, run date, reload window, and the latest admission in
--       clinical = "data as of"), and stores its ID in the psql variable :run_id (\gset).
-- Why:  every fact row and quality_log row points at the run that loaded it; reports show "data as of"
--       from the last successful run (ADR 0005). In a refresh this row is committed BEFORE the main
--       transaction, so a failed run is still on record.
INSERT INTO reporting.refresh_log (run_type, as_of, window_start, data_through)
SELECT :'run_type', :'as_of'::date, nullif(:'window_start', '')::date, max(admission_date)
FROM clinical.encounters
RETURNING run_id
\gset
