-- =====================================================================================
-- File:    reporting/ddl/10_fact_encounter.sql
-- Purpose: Creates fact_encounter, the central table: one row per clinical encounter.
-- Access:  WRITES to the reporting schema only (creates an empty table).
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- Design:  ADR 0001 (grain, specialty at the time, revenue measures, flags); ADR 0004 (provider row
--          valid on the admission date).
-- =====================================================================================

-- What: one row per clinical encounter (one patient's visit to one provider), after the 261 empty
--       duplicate copies are removed; keys to every dimension, the money billed and collected, and a
--       yes/no flag for every known data problem.
-- Why:  the grain all four questions share (ADR 0001). Flags instead of deletions keep every visit
--       countable both ways; the CHECK makes a negative stay impossible to load.
CREATE TABLE reporting.fact_encounter (
    encounter_id           integer  PRIMARY KEY,   -- clinical.encounters.encounter_id
    -- keys to the dimensions
    admission_date_key     integer  NOT NULL REFERENCES reporting.dim_date (date_key),
    discharge_date_key     integer           REFERENCES reporting.dim_date (date_key),  -- NULL if open or reversed
    patient_key            integer  NOT NULL REFERENCES reporting.dim_patient (patient_key),
    provider_key           integer  NOT NULL REFERENCES reporting.dim_provider (provider_key),
    department_key         integer  NOT NULL REFERENCES reporting.dim_department (department_key),
    specialty_key          integer  NOT NULL REFERENCES reporting.dim_specialty (specialty_key),
    -- visit details
    visit_type             text     NOT NULL CHECK (visit_type IN ('outpatient', 'inpatient', 'emergency')),
    admission_date         date     NOT NULL,
    discharge_date         date,
    length_of_stay_days    integer,
    discharge_disposition  text,                   -- raw; blank on open visits (R-14); 'expired' unreliable
    admission_source       text,
    -- lineage: where the numbers came from
    source_patient_id      integer  NOT NULL,      -- clinical patient_id before merging duplicates
    visit_specialty_id     integer  NOT NULL,      -- clinical encounters.specialty_id (overwritten, PHX-13)
    specialty_source       text     NOT NULL CHECK (specialty_source IN ('department', 'provider_history', 'visit')),
    -- measures (Q4): from the amounts, never from payment_status (BIL-10)
    charged_amount         numeric(12,2) NOT NULL DEFAULT 0,
    collected_amount       numeric(12,2) NOT NULL DEFAULT 0,
    bill_count             smallint NOT NULL DEFAULT 0,
    -- quality flags
    is_empty_visit         boolean  NOT NULL,      -- no diagnosis, procedure or bill (REL-06, R-09)
    is_open                boolean  NOT NULL,      -- no discharge date (ENC-07, R-14)
    dates_reversed         boolean  NOT NULL,      -- discharged before admitted (ENC-10, R-13)
    after_recorded_death   boolean  NOT NULL,      -- admitted after the patient's first 'expired' (ENC-12, R-15)
    repeated_death         boolean  NOT NULL,      -- an 'expired' visit of a patient who "died" twice or more (ENC-21)
    overlaps_previous      boolean  NOT NULL,      -- starts before the previous visit ended (ENC-14, R-16)
    specialty_differs      boolean  NOT NULL,      -- reported specialty differs from the raw one (SPA-10)
    unknown_patient        boolean  NOT NULL,      -- patient not in clinical.patients (ENC-01, R-10)
    unknown_provider       boolean  NOT NULL,      -- provider not in clinical.providers (ENC-02, R-11)
    has_overpaid_bill      boolean  NOT NULL,      -- a bill paid more than charged (BIL-05, R-27)
    loaded_run_id          integer  NOT NULL REFERENCES reporting.refresh_log (run_id),
    CHECK (discharge_date IS NULL OR discharge_date >= admission_date)
);
