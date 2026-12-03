-- =====================================================================================
-- File:    reporting/ddl/01_schema.sql
-- Purpose: Creates the empty `reporting` schema that holds the star schema (ADRs 0001-0006).
-- Access:  WRITES to the reporting schema only: drops and recreates it. The clinical schema is never
--          touched (CLAUDE.md constraint 2).
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- =====================================================================================

-- What: removes any earlier reporting schema, with every table in it.
-- Why:  the full build starts from nothing, so running it twice gives the same result (idempotent).
DROP SCHEMA IF EXISTS reporting CASCADE;

-- What: creates the empty reporting schema next to clinical, on the same server.
-- Why:  the reporting layer must sit apart from the clinical data (brief; CLAUDE.md constraint 1).
CREATE SCHEMA reporting;

-- What: a description stored with the schema, visible in any database tool.
-- Why:  anyone who finds the schema can tell what it is and where its rules are written down.
COMMENT ON SCHEMA reporting IS
    'Reporting star schema built from clinical (read-only). Design: erd/reporting_erd.md, decisions/0001-0006.';
