-- =====================================================================================
-- File:    reporting/build_all.sql
-- Purpose: FIRST-TIME build of the reporting layer: creates the schema and tables (ddl/), backfills the
--          provider history, then loads everything from clinical (load/), in one transaction.
-- Access:  READS clinical (SELECT only); DROPS and RECREATES the reporting schema. Never writes to
--          clinical (CLAUDE.md constraint 2).
-- Run:     DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql   (or healthtech_4x / healthtech_12x)
--          Then check it: DB=healthtech_1x ./scripts/psql.sh reporting/checks/verify_all.sql
-- Notes:   Run it ONCE per database. Afterwards keep the layer current with reporting/refresh/refresh.sh
--          (nightly and weekly); rerunning this file would throw away the provider history and the
--          refresh log built up since (ADR 0004, ADR 0005). One transaction: if any step fails, nothing
--          is kept. While it runs, readers of the reporting schema wait (the schema is being replaced).
-- =====================================================================================

\set ON_ERROR_STOP 1
\timing on

-- What: claims the refresh lock (an "advisory lock": a named lock only our scripts use) for this session.
-- Why:  a build and a refresh must never run at the same time (ADR 0005); stops here if one is running.
SELECT pg_try_advisory_lock(hashtext('healthtech_reporting_refresh')) AS got_lock
\gset
\if :got_lock
\else
    \echo 'Another build or refresh holds the lock: stopping without changing anything.'
    \quit
\endif

-- What: the run's settings: type, run date (today) and window ('' = whole history).
-- Why:  read by load/00_start_run.sql and load/04_choose_scope.sql.
\set run_type initial_full
\set window_start ''
SELECT current_date AS as_of
\gset

-- What: starts one transaction around the whole build.
-- Why:  all or nothing: a failed build leaves no half-built reporting layer behind.
BEGIN;

\echo '== DDL: schema and tables'
\ir ddl/01_schema.sql
\ir ddl/02_audit_tables.sql
\ir ddl/03_dim_date.sql
\ir ddl/04_dim_specialty.sql
\ir ddl/05_dim_department.sql
\ir ddl/06_dim_provider.sql
\ir ddl/07_dim_patient.sql
\ir ddl/08_dim_diagnosis.sql
\ir ddl/09_dim_procedure.sql
\ir ddl/10_fact_encounter.sql
\ir ddl/11_bridges.sql
\ir ddl/12_aggregates.sql
\ir ddl/13_indexes.sql

-- The nightly refresh (refresh/refresh.sql) runs the same load files in the same order, except that step 02
-- (provider history backfill, first build only) is replaced there by refresh/provider_changes.sql.
-- A new load step must be added to both lists.
\echo '== Load: dimensions, then the fact, then the bridges (always this order, ADR 0005)'
\ir load/00_start_run.sql
\echo '-- run_id' :run_id
\ir load/01_load_lookups.sql
\ir load/02_backfill_provider_history.sql
\echo '-- upgrade date (first day with a recorded department):' :upgrade_date
\ir load/03_load_dim_patient.sql
\ir load/04_choose_scope.sql
\ir load/05_load_fact_encounter.sql
\ir load/06_load_bridges.sql
\ir load/07_refresh_aggregates.sql
\ir load/08_finish_run.sql

-- What: makes the whole build permanent.
-- Why:  until here, readers still see the previous reporting layer (or none).
COMMIT;

-- What: releases the refresh lock.
-- Why:  the next refresh can start (it is also released automatically when the session ends).
SELECT pg_advisory_unlock(hashtext('healthtech_reporting_refresh'));
