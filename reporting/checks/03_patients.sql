-- =====================================================================================
-- File:    reporting/checks/03_patients.sql
-- Purpose: Verification of the patient dimension: V-22 to V-26.
-- Access:  Read-only; writes only to the temporary table verify_results.
-- Run:     through reporting/checks/verify_all.sql (needs 00_setup.sql).
-- Design:  ADR 0001 ("what counts as one patient"); R-04..R-07; PAT-01, PAT-02, PAT-07..10.
-- =====================================================================================

-- What: adds the patient checks: merges, every clinical patient accounted for, possible duplicates,
--       blanked birth dates, and city/region conflicts (people + merged copies).
-- Why:  one row per person is what makes distinct-patient counts (Q1) and readmissions (Q3) right.
INSERT INTO verify_results (check_id, check_description, expected_value, actual, detail, source, kind)
-- What: duplicate copies merged (R-04).
-- Why:  PAT-01.
SELECT 'V-22', 'Duplicate patients merged', 424, (SELECT count(*) FROM reporting.patient_merge_log), '',
       'PAT-01', 'scaled'
UNION ALL
-- What: clinical patients = people in dim_patient + merged copies.
-- Why:  every clinical patient is a person or a logged copy.
SELECT 'V-23', 'R  clinical patients = dim_patient people + merged copies',
       (SELECT count(*) FROM clinical.patients),
       (SELECT count(*) FROM reporting.dim_patient WHERE patient_key <> -1)
       + (SELECT count(*) FROM reporting.patient_merge_log), '', 'PAT-01', 'self'
UNION ALL
-- What: possible duplicates flagged, not merged (R-05).
-- Why:  PAT-02.
SELECT 'V-24', 'Possible duplicates flagged (not merged)', 77,
       (SELECT count(*) FROM reporting.dim_patient WHERE possible_duplicate), '', 'PAT-02', 'scaled'
UNION ALL
-- What: patients whose impossible birth date was blanked (R-06, logged).
-- Why:  1,715 patients: the three checks add up to 1,743 but overlap by 28 (PAT-07..09).
SELECT 'V-25', 'Impossible birth dates blanked (logged)', 1715,
       (SELECT count(*) FROM reporting.quality_log WHERE rule_id = 'R-06'), '', 'PAT-07..09', 'scaled'
UNION ALL
-- What: city/region conflicts in dim_patient plus those on the merged copies (same city map as PAT-10).
-- Why:  reconciles PAT-10 exactly (copies are not in dim_patient).
SELECT 'V-26', 'R  City not in its region (people + merged copies)', 36452,
       (SELECT count(*) FROM reporting.dim_patient WHERE city_region_conflict)
       + (SELECT count(*) FROM reporting.patient_merge_log ml
            JOIN clinical.patients p ON p.patient_id = ml.source_patient_id
            JOIN (VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
                         ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'),
                         ('Ho', 'Volta')) cr (city, region) ON cr.city = p.city
           WHERE p.region <> cr.region), '', 'PAT-10', 'scaled';
