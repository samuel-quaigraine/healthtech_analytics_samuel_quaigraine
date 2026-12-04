-- =====================================================================================
-- File:    reporting/ddl/12_aggregates.sql
-- Purpose: Creates the four pre-computed tables (C1-C4 of ADR 0003): the heavy part of each question,
--          worked out once per refresh instead of on every request.
-- Access:  WRITES to the reporting schema only (creates empty tables).
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- Design:  ADR 0003 (decided in phase 14): on the star schema alone all four questions missed 2 s at 12x
--          (16.4 / 14.4 / 5.5 / 2.9 s; benchmarks/results/reporting/12x/*_from_fact_timings.txt). Each
--          table is rebuilt from the fact and bridges by load/07_refresh_aggregates.sql in the same
--          transaction as the detail, and reconciled with it by reporting/checks/06_aggregates.sql.
-- =====================================================================================

-- What: C1, one row per specialty (at the time) x visit type x admission month: visits, distinct people,
--       and empty visits.
-- Why:  Q1 needs "distinct patients" per month, which means sorting every visit on each request (12 s of
--       16.5 s at 12x); stored per month, Q1 reads about 864 rows. Distinct patients are valid per month
--       only: they can't be added across months (one person seen in two months counts twice).
CREATE TABLE reporting.agg_monthly_workload (
    specialty_key      integer  NOT NULL REFERENCES reporting.dim_specialty (specialty_key),
    visit_type         text     NOT NULL,
    year_month         text     NOT NULL,
    encounters         integer  NOT NULL,    -- visits with a diagnosis, procedure or bill
    distinct_patients  integer  NOT NULL,    -- distinct people among those visits
    empty_encounters   integer  NOT NULL,    -- visits with none of them (REL-06)
    PRIMARY KEY (specialty_key, visit_type, year_month)
);

-- What: C2, one row per condition x procedure: visits with both, and the inputs of the "expected if
--       random" formula (visits with each side, and the base of visits that have both kinds of code).
-- Why:  Q2's counts need large joins of the two bridges that spill to disk at 12x; stored, Q2 reads 300 rows
--       and works out expected count and lift on the fly.
CREATE TABLE reporting.agg_condition_treatment_pairs (
    diagnosis_key          integer NOT NULL REFERENCES reporting.dim_diagnosis (diagnosis_key),
    procedure_key          integer NOT NULL REFERENCES reporting.dim_procedure (procedure_key),
    visits_together        integer NOT NULL,
    visits_with_diagnosis  integer NOT NULL,  -- among visits with at least one diagnosis and one procedure
    visits_with_procedure  integer NOT NULL,  -- same base
    base_visits            integer NOT NULL,  -- visits with at least one diagnosis and one procedure
    PRIMARY KEY (diagnosis_key, procedure_key)
);

-- What: C3, one row per closed, documented inpatient or emergency stay, with its next visit already found
--       and one yes/no column per hole of the readmission definition.
-- Why:  finding each patient's next visit sorts the whole fact table on every request (5.5 s at 12x).
--       Keeping the yes/no columns, not just the final rate, lets Q3 show the headline, the death-rule
--       variant, and Dr. Mensah's two open choices (emergency stays as index stays; outpatient returns)
--       without re-pairing visits (ADR 0006).
CREATE TABLE reporting.readmission_index_stay (
    encounter_id                 integer PRIMARY KEY,  -- a fact visit; no foreign key: the refresh deletes the
                                                       -- scope's fact rows first and rebuilds this table whole after
    specialty_key                integer NOT NULL REFERENCES reporting.dim_specialty (specialty_key),
    visit_type                   text    NOT NULL CHECK (visit_type IN ('inpatient', 'emergency')),
    discharge_date               date    NOT NULL,
    is_judgeable                 boolean NOT NULL,  -- discharged at least 30 days before the data ends (RDM-15)
    is_planned_readmission       boolean NOT NULL,  -- discharged as planned_readmission (RDM-04)
    is_transfer_next_day         boolean NOT NULL,  -- transferred, next visit within 1 day (RDM-07)
    is_alive                     boolean NOT NULL,  -- not 'expired', not after a recorded death (RDM-05, RDM-06)
    next_visit_type              text,              -- the return's visit type, if any (RDM-09)
    is_readmitted                boolean NOT NULL,  -- next real visit 0-30 days after discharge
    is_readmitted_death_rules    boolean NOT NULL   -- same, and the return is not after a recorded death
);

-- What: C4, one row per specialty (at the time) x admission month: visits billed, bills, charged, collected.
-- Why:  Q4 otherwise reads the whole fact table (2.9 s at 12x); stored, it reads about 288 rows. Both
--       measures are plain sums, so they also add up correctly across months and specialties.
CREATE TABLE reporting.agg_monthly_revenue (
    specialty_key   integer NOT NULL REFERENCES reporting.dim_specialty (specialty_key),
    year_month      text    NOT NULL,
    visits_billed   integer NOT NULL,
    bills           integer NOT NULL,
    charged         numeric NOT NULL,
    collected       numeric NOT NULL,
    PRIMARY KEY (specialty_key, year_month)
);
