-- =====================================================================================
-- File:    reporting/refresh/refresh.sql
-- Purpose: Keeps the reporting layer current. nightly: reloads every patient with a visit admitted in
--          the last 31 days or still open; weekly_full: reloads every patient. Both run the provider
--          change check first. Dimensions, then the fact, then the bridges, in one transaction.
-- Access:  READS clinical (SELECT only); WRITES the reporting schema (never drops it: the provider history
--          and the refresh log are kept).
-- Run:     use the wrapper, which also records failures:
--            reporting/refresh/refresh.sh healthtech_1x nightly
--            reporting/refresh/refresh.sh healthtech_1x weekly_full
--          psql variables: mode (nightly | weekly_full), as_of (YYYY-MM-DD, '' = today), days (window, 31).
-- Design:  ADR 0005 (schedule, window, idempotence, locking); ADR 0004 (change check).
-- =====================================================================================

\set ON_ERROR_STOP 1
\timing on

-- What: default values for the settings the wrapper didn't pass (":{?name}" = is the variable set?).
-- Why:  running the file by hand still does the standard nightly refresh.
\if :{?mode}
\else
    \set mode nightly
\endif
\if :{?days}
\else
    \set days 31
\endif
\if :{?as_of}
\else
    \set as_of ''
\endif

-- What: claims the refresh lock (an "advisory lock": a named lock only our scripts use) for this session.
-- Why:  two refreshes (cron plus a manual run) must never collide; the second one stops at once (ADR 0005).
SELECT pg_try_advisory_lock(hashtext('healthtech_reporting_refresh')) AS got_lock
\gset
\if :got_lock
\else
    \echo 'REFRESH SKIPPED: another build or refresh holds the lock. Nothing was changed; check reporting.refresh_log.'
    \quit
\endif

-- What: marks as 'failed' any run still 'running' from before (its process died, e.g. a server restart).
-- Why:  this session holds the lock, so no other run is in progress; a stuck row must never look current.
UPDATE reporting.refresh_log
SET status = 'failed', finished_at = clock_timestamp(),
    message = 'never finished (process stopped); found and closed by run started ' || clock_timestamp()
WHERE status = 'running';

-- What: the run's settings: run date (today unless given), window start (run date - days for a nightly,
--       '' = whole history for a weekly rebuild), and the run type for refresh_log.
-- Why:  read by load/00_start_run.sql and load/04_choose_scope.sql.
SELECT coalesce(nullif(:'as_of', ''), current_date::text)                          AS as_of,
       CASE WHEN :'mode' = 'nightly'
            THEN (coalesce(nullif(:'as_of', '')::date, current_date) - :days)::text
            ELSE '' END                                                            AS window_start,
       :'mode'                                                                     AS run_type
\gset

-- What: the latest admission date the last successful run had seen.
-- Why:  the provider change check dates a move by the first visit in the new department after it.
SELECT coalesce(max(data_through), DATE '1900-01-01') AS last_data_through
FROM reporting.refresh_log
WHERE status = 'success'
\gset

\echo '== Refresh' :run_type 'as of' :as_of ', window from' :window_start '(empty = whole history)'

-- What: records the start of the run in refresh_log, committed at once (outside the transaction below).
-- Why:  if the run fails, the row is still there for refresh.sh to mark 'failed' (ADR 0005).
\ir ../load/00_start_run.sql
\echo '-- run_id' :run_id

-- What: starts the run's transaction; every clinical table is read as of the same moment.
-- Why:  REPEATABLE READ: a visit is never loaded without the bills written a second later; readers of the
--       reporting tables keep seeing yesterday's data until COMMIT (ADR 0005).
BEGIN ISOLATION LEVEL REPEATABLE READ;

-- The first build (build_all.sql) runs the same load files in the same order, except that it runs
-- load/02_backfill_provider_history.sql where this file runs provider_changes.sql.
-- A new load step must be added to both lists.
\echo '== Dimensions'
\ir ../load/01_load_lookups.sql
\ir provider_changes.sql
\ir ../load/03_load_dim_patient.sql
\echo '== Facts and bridges for the patients in scope'
\ir ../load/04_choose_scope.sql
\ir ../load/05_load_fact_encounter.sql
\ir ../load/06_load_bridges.sql
\echo '== Pre-computed tables (ADR 0003)'
\ir ../load/07_refresh_aggregates.sql
\ir ../load/08_finish_run.sql

-- What: makes the refresh permanent; readers see the new data from now on, all at once.
-- Why:  until here nothing the readers see has changed.
COMMIT;

-- What: releases the refresh lock.
-- Why:  the next run can start (it is also released automatically when the session ends).
SELECT pg_advisory_unlock(hashtext('healthtech_reporting_refresh'));

-- What: shows the finished run's log row.
-- Why:  the person or cron log reading the output sees what the run did.
SELECT run_id, run_type, as_of, window_start, data_through, status, patients_reloaded, visits_reloaded,
       finished_at - started_at AS duration
FROM reporting.refresh_log
WHERE run_id = :run_id;
