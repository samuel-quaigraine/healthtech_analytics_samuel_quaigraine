-- =====================================================================================
-- File:    reporting/build_all.sql
-- Purpose: Builds the whole reporting layer from scratch: creates the schema and tables (ddl/), then
--          loads them from clinical (load/), in one transaction.
-- Access:  READS clinical (SELECT only); DROPS and RECREATES the reporting schema. Never writes to
--          clinical (CLAUDE.md constraint 2).
-- Run:     DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql   (or healthtech_4x / healthtech_12x)
--          Then check it: DB=healthtech_1x ./scripts/psql.sh reporting/checks/verify_load.sql
-- Notes:   One transaction: if any step fails, nothing is kept and the previous reporting schema stays
--          as it was. While it runs, readers of the reporting schema wait (the schema is being replaced);
--          the nightly refresh (ADR 0005) reloads in place instead, so readers never wait.
-- =====================================================================================

\set ON_ERROR_STOP 1
\set run_type initial_full
\timing on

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

\echo '== Load: dimensions, then the fact, then the bridges (always this order, ADR 0005)'
\ir load/00_start_run.sql
\echo '-- run_id' :run_id
\ir load/01_load_lookups.sql
\ir load/02_backfill_provider_history.sql
\echo '-- upgrade date (first day with a recorded department):' :upgrade_date
\ir load/03_load_dim_patient.sql
\ir load/04_load_fact_encounter.sql
\ir load/05_load_bridges.sql
\ir load/06_finish_run.sql

-- What: makes the whole build permanent.
-- Why:  until here, readers still see the previous reporting layer (or none).
COMMIT;
