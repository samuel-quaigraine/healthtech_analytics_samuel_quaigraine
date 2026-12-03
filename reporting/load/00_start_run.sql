-- =====================================================================================
-- File:    reporting/load/00_start_run.sql
-- Purpose: Opens a row in refresh_log for this run and keeps its run_id for the other load files.
-- Access:  WRITES to reporting.refresh_log only.
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
--          (needs the psql variable run_type, set by build_all.sql).
-- =====================================================================================

-- What: records that a run has started, and stores its ID in the psql variable :run_id (\gset).
-- Why:  every fact row and every quality_log row points at the run that loaded it (ADR 0005).
INSERT INTO reporting.refresh_log (run_type, window_start)
VALUES (:'run_type', NULL)
RETURNING run_id
\gset
