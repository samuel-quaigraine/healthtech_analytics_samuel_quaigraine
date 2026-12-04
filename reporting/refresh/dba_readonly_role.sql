-- =====================================================================================
-- File:    reporting/refresh/dba_readonly_role.sql
-- Purpose: FOR THE DBA, NOT RUN BY THE REPORTING TEAM. Creates the database role the refresh should run
--          as: it can only READ clinical, and owns the reporting schema.
-- Access:  Creates two roles and changes PERMISSIONS on the clinical schema (GRANT SELECT). It does not
--          change any clinical table, column, index or row. Because it touches the clinical schema's
--          permissions, the reporting team does not run it (CLAUDE.md constraint 2); the DBA decides.
-- Run:     by the DBA, as a superuser, once per database:
--            psql -d <database> -f reporting/refresh/dba_readonly_role.sql
--          then give the login a password interactively (psql asks for it; it is never typed on the command
--          line or stored in a file):   \password reporting_refresh
--          and set the refresh's connection to log in as reporting_refresh (see SCHEDULE.md).
-- Design:  ADR 0005, "The refresh accidentally changing clinical data": the database itself, not good
--          intentions, makes a write to clinical impossible.
-- =====================================================================================

\set ON_ERROR_STOP 1

-- What: a group role that may only read the clinical tables.
-- Why:  one place to grant read access; anyone added to it can read clinical and nothing more.
CREATE ROLE clinical_reader NOLOGIN;

-- What: lets the group see the clinical schema and read (SELECT) every table in it, now and in future.
-- Why:  SELECT is all the refresh needs; no INSERT, UPDATE, DELETE, TRUNCATE or DDL is granted.
GRANT USAGE ON SCHEMA clinical TO clinical_reader;
-- What: read access on every existing clinical table.
-- Why:  as above.
GRANT SELECT ON ALL TABLES IN SCHEMA clinical TO clinical_reader;
-- What: read access on clinical tables created later by the clinical system's owner.
-- Why:  a new clinical table must not silently break (or widen) the refresh's access.
ALTER DEFAULT PRIVILEGES IN SCHEMA clinical GRANT SELECT ON TABLES TO clinical_reader;

-- What: the login the nightly refresh uses, a member of clinical_reader. It has no password yet: the DBA
--       sets one afterwards with psql's \password command, which prompts for it.
-- Why:  the refresh logs in as this role, so it can read clinical but never write to it; no password ever
--       appears in this file, the repository or a shell history.
CREATE ROLE reporting_refresh LOGIN IN ROLE clinical_reader;

-- What: hands the reporting schema and everything in it to the refresh role.
-- Why:  the refresh must create temporary tables and write every reporting table (it owns them).
ALTER SCHEMA reporting OWNER TO reporting_refresh;
-- What: lets the refresh role create temporary tables in this database.
-- Why:  every load step uses temporary tables (scope, marked rows).
GRANT TEMPORARY ON DATABASE :"DBNAME" TO reporting_refresh;

-- What: makes the refresh role the owner of every existing reporting table (run after the first build).
-- Why:  tables created by the first build belong to whoever ran it; the refresh must be able to change them.
SELECT format('ALTER TABLE reporting.%I OWNER TO reporting_refresh;', tablename)
FROM pg_tables WHERE schemaname = 'reporting'
\gexec

-- What: shows what the refresh role can do on a clinical table: it must be SELECT only.
-- Why:  the DBA can confirm the result before switching the refresh over.
SELECT table_name, string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privileges
FROM information_schema.role_table_grants
WHERE grantee = 'clinical_reader' AND table_schema = 'clinical'
GROUP BY table_name
ORDER BY table_name;
