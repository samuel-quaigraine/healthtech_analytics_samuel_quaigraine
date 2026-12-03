-- =====================================================================================
-- File:    reporting/ddl/11_bridges.sql
-- Purpose: Creates the two bridge tables that link visits to their diagnoses and procedures.
-- Access:  WRITES to the reporting schema only (creates empty tables).
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- Design:  ADR 0002 (bridges, distinct-visit counting); DIA-04, DIA-05, PRC-03.
-- =====================================================================================

-- What: one row per condition on one visit ("bridge" = a link table between the fact and a dimension).
-- Why:  a visit has many conditions and a condition many visits; the bridge links them without
--       multiplying the fact. The primary key stops a condition being counted twice on one visit:
--       a repeat makes the load fail instead of quietly double-counting (DIA-05).
CREATE TABLE reporting.bridge_encounter_diagnosis (
    encounter_id             integer NOT NULL REFERENCES reporting.fact_encounter (encounter_id),
    diagnosis_key            integer NOT NULL REFERENCES reporting.dim_diagnosis (diagnosis_key),
    is_primary               boolean NOT NULL,     -- unreliable on 362 visits (DIA-07, R-20)
    implausible_for_patient  boolean NOT NULL,     -- code doesn't fit the patient's sex or age (R-21)
    PRIMARY KEY (encounter_id, diagnosis_key)
);

-- What: one row per procedure on one visit, with who performed it and when.
-- Why:  the treatment side of Q2; same protection against counting a procedure twice (PRC-03).
CREATE TABLE reporting.bridge_encounter_procedure (
    encounter_id             integer NOT NULL REFERENCES reporting.fact_encounter (encounter_id),
    procedure_key            integer NOT NULL REFERENCES reporting.dim_procedure (procedure_key),
    performing_provider_id   integer,
    performed_at             date,
    implausible_for_patient  boolean NOT NULL,     -- obstetric delivery on a patient coded male (R-29)
    PRIMARY KEY (encounter_id, procedure_key)
);
