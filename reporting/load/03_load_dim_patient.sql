-- =====================================================================================
-- File:    reporting/load/03_load_dim_patient.sql
-- Purpose: Fills dim_patient with one row per person: duplicate copies merged and logged, sex and
--          birth date cleaned, quality flags set.
-- Access:  READS clinical (SELECT only); WRITES reporting.dim_patient, patient_merge_log, quality_log.
--          The temporary table vanishes at the end of the session.
-- Run:     through reporting/build_all.sql or reporting/refresh/refresh.sql (needs :run_id).
--          Safe to re-run: every patient is recomputed (cheap: one read of clinical.patients); new merges
--          are added, people are inserted or updated in place, the R-06 log is rewritten (ADR 0005).
-- Design:  ADR 0001 ("what counts as one patient"); cleaning rules R-01, R-04..R-07, R-10. Matching rules
--          are the same as findings/patients/patients_checks.sql, so the counts can be compared
--          (expected at 1x: 424 merges, 77 possible duplicates, 1,715 blanked birth dates).
-- =====================================================================================

-- What: every patient with cleaned name and sex, their position among patients who share ALL their
--       cleaned details (copy_number, ordered by ID), the original's ID, and the group sizes.
-- Why:  copy_number > 1 = a duplicate copy to merge (PAT-01); same name and birth date but different
--       details = a possible duplicate to flag, not merge (PAT-02).
CREATE TEMP TABLE patient_clean AS
WITH
-- What: names trimmed and lower-cased, sex mapped with ISO 5218 (1/M/m/Male -> M, 2/F/f/Female -> F).
-- Why:  duplicates hide behind capitals, spaces and different sex spellings (PAT-03, PAT-04).
normalised AS (
    SELECT p.*,
           lower(trim(first_name)) AS first_clean,
           lower(trim(last_name))  AS last_clean,
           CASE WHEN sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                WHEN sex IN ('F', 'f', 'Female', '2') THEN 'F'
                ELSE 'Unknown' END AS sex_clean
    FROM clinical.patients p
)
SELECT n.*,
       row_number()  OVER all_details AS copy_number,
       first_value(patient_id) OVER (PARTITION BY first_clean, last_clean, date_of_birth, sex_clean,
                                                  city, region, registered_at
                                     ORDER BY patient_id) AS master_id,
       count(*)      OVER (PARTITION BY first_clean, last_clean, date_of_birth, sex_clean,
                                        city, region, registered_at) AS same_all,
       count(*)      OVER (PARTITION BY first_clean, last_clean, date_of_birth) AS same_name_dob
FROM normalised n
WINDOW all_details AS (PARTITION BY first_clean, last_clean, date_of_birth, sex_clean,
                                    city, region, registered_at ORDER BY patient_id);

-- What: logs each duplicate copy and the original it is merged into.
-- Why:  R-04: merges change counts, so each one is recorded and can be undone.
INSERT INTO reporting.patient_merge_log (source_patient_id, master_patient_id, matched_on, run_id)
SELECT patient_id, master_id,
       'cleaned first and last name, date of birth, sex (ISO 5218), city, region, registered_at',
       :run_id
FROM patient_clean
WHERE copy_number > 1
ON CONFLICT (source_patient_id) DO NOTHING;

-- What: the "Unknown patient" row, key -1.
-- Why:  95 visits name patients missing from the extract (ENC-01); they point here (R-10).
INSERT INTO reporting.dim_patient (patient_key, patient_id, sex)
VALUES (-1, NULL, 'Unknown')
ON CONFLICT (patient_key) DO NOTHING;

-- What: one row per person (originals only), with cleaned sex, birth date blanked where impossible,
--       and the quality flags; a person already loaded gets the latest values (corrections overwrite:
--       patient details are not tracked as history).
-- Why:  R-01 sex mapping; R-06 impossible birth dates (after the data ends, before 1900, or after
--       registration: PAT-07..09); R-07 city and region conflict (PAT-10, same city map as the check);
--       R-05 possible duplicates flagged (PAT-02); merged_copies counts the copies merged in (PAT-01).
INSERT INTO reporting.dim_patient (patient_id, sex, birth_date, city, region, city_region_conflict,
                                   possible_duplicate, merged_copies, registered_at)
SELECT pc.patient_id,
       pc.sex_clean,
       CASE WHEN pc.date_of_birth > (SELECT max(admission_date) FROM clinical.encounters)
              OR pc.date_of_birth < DATE '1900-01-01'
              OR pc.date_of_birth > pc.registered_at
            THEN NULL ELSE pc.date_of_birth END,
       pc.city,
       pc.region,
       coalesce(pc.region <> cr.region, false),
       pc.same_name_dob > 1 AND pc.same_all = 1,
       pc.same_all - 1,
       pc.registered_at
FROM patient_clean pc
LEFT JOIN (VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
                  ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'), ('Ho', 'Volta'))
          AS cr (city, region) ON cr.city = pc.city
WHERE pc.copy_number = 1
ON CONFLICT (patient_id) DO UPDATE
    SET sex                  = EXCLUDED.sex,                  birth_date         = EXCLUDED.birth_date,
        city                 = EXCLUDED.city,                 region             = EXCLUDED.region,
        city_region_conflict = EXCLUDED.city_region_conflict, possible_duplicate = EXCLUDED.possible_duplicate,
        merged_copies        = EXCLUDED.merged_copies,        registered_at      = EXCLUDED.registered_at;

-- What: removes the previous runs' R-06 log rows.
-- Why:  the log below is rewritten for every patient, so it always shows the current state once.
DELETE FROM reporting.quality_log WHERE rule_id = 'R-06';

-- What: logs every birth date blanked by R-06, with the original value.
-- Why:  the age of these patients becomes unknown; the log shows which and why.
INSERT INTO reporting.quality_log (run_id, source_table, source_id, rule_id, finding_id, action, detail)
SELECT :run_id, 'patients', pc.patient_id, 'R-06', 'PAT-07..09', 'NULL',
       'date_of_birth ' || pc.date_of_birth || ' impossible; set to unknown'
FROM patient_clean pc
WHERE pc.date_of_birth > (SELECT max(admission_date) FROM clinical.encounters)
   OR pc.date_of_birth < DATE '1900-01-01'
   OR pc.date_of_birth > pc.registered_at;
