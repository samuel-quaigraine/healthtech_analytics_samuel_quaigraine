-- =====================================================================================
-- File:    reporting/ddl/02_audit_tables.sql
-- Purpose: Creates the three load-audit tables: refresh_log (one row per run), quality_log (every
--          row a cleaning rule removed or changed) and patient_merge_log (every duplicate patient merged).
-- Access:  WRITES to the reporting schema only (creates empty tables).
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- Design:  ADR 0001 (nothing silently deleted), ADR 0005 (refresh log, "data as of").
-- =====================================================================================

-- What: one row per load or refresh run: when it ran, what window it reloaded, whether it succeeded.
-- Why:  reports show "data as of" the last successful run; the on-duty person reads failures here (ADR 0005).
CREATE TABLE reporting.refresh_log (
    run_id         integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_type       text        NOT NULL CHECK (run_type IN ('initial_full', 'nightly', 'weekly_full')),
    started_at     timestamptz NOT NULL DEFAULT clock_timestamp(),
    finished_at    timestamptz,
    as_of          date        NOT NULL,     -- the run date the window is counted back from
    window_start   date,                     -- NULL = the whole history
    data_through   date,                     -- latest admission in clinical when the run read it: "data as of"
    status         text        NOT NULL DEFAULT 'running' CHECK (status IN ('running', 'success', 'failed')),
    patients_reloaded integer,               -- patients whose visits were deleted and reloaded
    visits_reloaded   integer,               -- fact rows inserted by this run
    message        text
);

-- What: one row each time a cleaning rule excluded, corrected or blanked a clinical row.
-- Why:  every number the reporting layer changes can be traced to a rule (R-xx) and a finding ID.
CREATE TABLE reporting.quality_log (
    log_id        bigint  GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id        integer NOT NULL REFERENCES reporting.refresh_log (run_id),
    source_table  text    NOT NULL,          -- the clinical table the row came from
    source_id     bigint  NOT NULL,          -- that row's ID in clinical
    rule_id       text    NOT NULL,          -- cleaning rule, findings/field_reliability/cleaning_rules.md
    finding_id    text    NOT NULL,          -- the finding the rule answers
    action        text    NOT NULL CHECK (action IN ('EXCLUDE', 'STANDARDISE', 'NULL')),
    detail        text,
    charge_amount numeric(12,2),             -- billing rows only: the bill's charge as stored in clinical
    paid_amount   numeric(12,2)              -- billing rows only: the bill's payment as stored in clinical
);

-- What: one row per duplicate patient copy merged into its original (PAT-01, cleaning rule R-04).
-- Why:  a merge changes distinct-patient counts and readmissions, so each one must be checkable and undoable.
CREATE TABLE reporting.patient_merge_log (
    source_patient_id  integer PRIMARY KEY,  -- the copy (clinical patient_id)
    master_patient_id  integer NOT NULL,     -- the original it was merged into
    matched_on         text    NOT NULL,
    run_id             integer NOT NULL REFERENCES reporting.refresh_log (run_id)
);
