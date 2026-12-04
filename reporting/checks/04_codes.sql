-- =====================================================================================
-- File:    reporting/checks/04_codes.sql
-- Purpose: Verification of the diagnosis and procedure dimensions and bridges: V-27 to V-32.
-- Access:  Read-only; writes only to the temporary table verify_results.
-- Run:     through reporting/checks/verify_all.sql (needs 00_setup.sql).
-- Design:  ADR 0002; R-02, R-19; DIA-01, DIA-02, DIA-04, DIA-05, PRC-02, PRC-03.
-- =====================================================================================

-- What: adds the code checks: conditions and procedures in the dimensions, dots restored, copies dropped,
--       and every clinical diagnosis and procedure linked or logged.
-- Why:  Q2 counts conditions by their dotted code and visits through the bridges (ADR 0002).
INSERT INTO verify_results (check_id, check_description, expected_value, actual, detail, source, kind)
-- What: rows in the two code dimensions (codes are not copied by scale_up.py).
-- Why:  20 conditions once the dot is restored (DIA-02); 15 procedures.
SELECT 'V-27', 'dim_diagnosis rows (conditions)', 20, (SELECT count(*) FROM reporting.dim_diagnosis), '',
       'DIA-02', 'fixed'
UNION ALL
-- What: counts the rows in the procedure dimension.
-- Why:  the 15 procedure codes, each with one description (PRC-01).
SELECT 'V-28', 'dim_procedure rows', 15, (SELECT count(*) FROM reporting.dim_procedure), '',
       'diagnosis_procedure_pairs.csv', 'fixed'
UNION ALL
-- What: dots restored (R-02) and diagnosis copies dropped (R-19), from the quality log.
-- Why:  DIA-01, DIA-04.
SELECT 'V-29', 'ICD-10 dots restored (logged)', 15114,
       (SELECT count(*) FROM reporting.quality_log WHERE rule_id = 'R-02'), '', 'DIA-01', 'scaled'
UNION ALL
-- What: counts diagnosis copies dropped, from the quality log.
-- Why:  the exact copies of DIA-04, each logged rather than silently removed.
SELECT 'V-30', 'Diagnosis copies dropped (logged)', 2100,
       (SELECT count(*) FROM reporting.quality_log WHERE rule_id = 'R-19'), '', 'DIA-04', 'scaled'
UNION ALL
-- What: clinical diagnoses = bridge rows + dropped copies; clinical procedures = bridge rows.
-- Why:  every diagnosis and procedure is linked or logged; the bridges' primary keys held (DIA-05, PRC-03).
SELECT 'V-31', 'R  clinical diagnoses = bridge rows + dropped copies',
       (SELECT count(*) FROM clinical.diagnoses),
       (SELECT count(*) FROM reporting.bridge_encounter_diagnosis)
       + (SELECT count(*) FROM reporting.quality_log WHERE rule_id = 'R-19'), '', 'DIA-04, DIA-05', 'self'
UNION ALL
-- What: compares clinical procedures with the procedure bridge rows.
-- Why:  every procedure is linked: nothing is dropped (PRC-03).
SELECT 'V-32', 'R  clinical procedures = bridge rows',
       (SELECT count(*) FROM clinical.procedures),
       (SELECT count(*) FROM reporting.bridge_encounter_procedure), '', 'PRC-02, PRC-03', 'self';
