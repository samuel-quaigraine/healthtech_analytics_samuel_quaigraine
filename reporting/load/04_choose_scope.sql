-- =====================================================================================
-- File:    reporting/load/04_choose_scope.sql
-- Purpose: Chooses which patients' visits this run deletes and reloads (the "scope"): every patient on a
--          full build or weekly rebuild; on a nightly refresh, only the patients touched by recent data.
-- Access:  READS clinical and reporting; creates two temporary tables (gone at the end of the session).
-- Run:     through reporting/build_all.sql or reporting/refresh/refresh.sql (needs the psql variable
--          window_start: '' = whole history, else a date).
-- Design:  ADR 0005. A nightly reloads the WHOLE history of each touched patient, not just the window:
--          a new visit can change an older visit's flags (after a recorded death, overlap) and its
--          readmission status, and those must be recomputed from all of the patient's visits.
-- =====================================================================================

-- What: the patients in scope: on a full run, everyone; on a nightly, every patient with a visit admitted
--       since window_start, a visit still open in clinical, a visit still open in reporting (it may have
--       been discharged since), or a reporting visit since window_start (it may have been deleted).
-- Why:  late discharges and procedures arrive up to 25 days after admission (REL-15); 31 days plus open
--       visits catches all of them. Diagnoses and bills arrive with the visit (REL-16, BIL-11).
CREATE TEMP TABLE scope_patients AS
SELECT patient_id
FROM clinical.encounters
WHERE :'window_start' = ''
   OR admission_date >= nullif(:'window_start', '')::date
   OR discharge_date IS NULL
UNION
SELECT source_patient_id
FROM reporting.fact_encounter
WHERE :'window_start' = ''
   OR admission_date >= nullif(:'window_start', '')::date
   OR is_open;

-- What: every visit of the patients in scope, in clinical or already in reporting.
-- Why:  these visits (and their bills, diagnoses, procedures and log rows) are deleted and reloaded;
--       visits that vanished from clinical disappear from reporting too.
CREATE TEMP TABLE scope_encounters AS
SELECT encounter_id
FROM clinical.encounters
WHERE patient_id IN (SELECT patient_id FROM scope_patients)
UNION
SELECT encounter_id
FROM reporting.fact_encounter
WHERE source_patient_id IN (SELECT patient_id FROM scope_patients);

-- What: row counts and value spreads for the two temporary tables.
-- Why:  temporary tables have no statistics until analysed; without them the planner guesses badly.
ANALYZE scope_patients;
ANALYZE scope_encounters;
