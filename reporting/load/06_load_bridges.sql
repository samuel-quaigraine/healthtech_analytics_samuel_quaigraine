-- =====================================================================================
-- File:    reporting/load/06_load_bridges.sql
-- Purpose: (Re)fills the two bridge tables for the visits in scope (which conditions and which
--          procedures are on which visit), with the ICD-10 dot restored, copied diagnosis rows dropped,
--          and implausible codes flagged.
-- Access:  READS clinical (SELECT only); WRITES the reporting bridges and quality_log. The temporary
--          table vanishes at the end of the session.
-- Run:     through reporting/build_all.sql or reporting/refresh/refresh.sql (needs :run_id and
--          scope_encounters; 05_load_fact_encounter.sql has already deleted the scope's old links).
-- Design:  ADR 0002; cleaning rules R-02, R-19, R-21, R-29. Expected at 1x: 15,114 dot fixes (DIA-01),
--          2,100 copies dropped (DIA-04); the primary keys then hold (DIA-05, PRC-03).
-- =====================================================================================

-- What: every diagnosis row of the visits in scope, with its dotted code and a mark for exact copies
--       (identical to an earlier row apart from diagnosis_id; copies are on the same visit).
-- Why:  R-02 restores the dot (I639 -> I63.9); R-19 drops copies, which would double their pairs in Q2.
CREATE TEMP TABLE diagnoses_marked AS
SELECT d.*,
       CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
            THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
            ELSE d.icd10_code END                                             AS clean_code,
       row_number() OVER (PARTITION BY d.encounter_id, d.icd10_code, d.icd10_description,
                                       d.is_primary, d.diagnosed_at
                          ORDER BY d.diagnosis_id) > 1                         AS is_copy
FROM clinical.diagnoses d
WHERE d.encounter_id IN (SELECT encounter_id FROM scope_encounters);

-- What: logs every code whose dot was restored, and every copied row dropped.
-- Why:  R-02 and R-19 change what Q2 counts, so each change is traceable (DIA-01, DIA-04).
INSERT INTO reporting.quality_log (run_id, source_table, source_id, rule_id, finding_id, action, detail)
SELECT :run_id, 'diagnoses', diagnosis_id, 'R-02', 'DIA-01', 'STANDARDISE', icd10_code || ' -> ' || clean_code
FROM diagnoses_marked WHERE clean_code <> icd10_code
UNION ALL
SELECT :run_id, 'diagnoses', diagnosis_id, 'R-19', 'DIA-04', 'EXCLUDE', 'exact copy of an earlier diagnosis row'
FROM diagnoses_marked WHERE is_copy;

-- What: one row per condition on one visit, with the primary flag and an "implausible for this patient"
--       flag (delivery or female breast cancer on a patient coded male; delivery under 10 or over 60;
--       newborn code over age 1), using the cleaned sex and birth date from dim_patient.
-- Why:  the condition side of Q2 (ADR 0002). Implausible codes are kept and flagged, never changed (R-21).
INSERT INTO reporting.bridge_encounter_diagnosis (encounter_id, diagnosis_key, is_primary, implausible_for_patient)
SELECT dm.encounter_id,
       dg.diagnosis_key,
       dm.is_primary,
       coalesce(
           (dm.clean_code IN ('O80', 'C50.911') AND pt.sex = 'M')
        OR (dm.clean_code = 'O80'    AND ((f.admission_date - pt.birth_date) / 365.25 < 10
                                       OR (f.admission_date - pt.birth_date) / 365.25 > 60))
        OR (dm.clean_code = 'Z38.00' AND (f.admission_date - pt.birth_date) / 365.25 > 1),
           false)
-- What: links each kept diagnosis to its condition, its visit's fact row and the patient (inner joins).
-- Why:  every clean code is in dim_diagnosis (DIA-03) and every visit with a diagnosis is in the fact; a row
--       lost here would make check V-31 (diagnoses = bridge rows + dropped copies) fail and stop verify_all.
FROM diagnoses_marked dm
JOIN reporting.dim_diagnosis  dg ON dg.icd10_code  = dm.clean_code
JOIN reporting.fact_encounter f  ON f.encounter_id = dm.encounter_id
JOIN reporting.dim_patient    pt ON pt.patient_key = f.patient_key
WHERE NOT dm.is_copy;

-- What: one row per procedure on one visit in scope, with who performed it and when, and a flag for
--       obstetric delivery (59400) on a patient coded male.
-- Why:  the treatment side of Q2 (ADR 0002); implausible codes kept and flagged (R-29).
INSERT INTO reporting.bridge_encounter_procedure (encounter_id, procedure_key, performing_provider_id,
                                                  performed_at, implausible_for_patient)
SELECT p.encounter_id,
       dp.procedure_key,
       p.provider_id,
       p.performed_at,
       p.cpt_code = '59400' AND pt.sex = 'M'
FROM clinical.procedures p
JOIN reporting.dim_procedure  dp ON dp.cpt_code    = p.cpt_code
JOIN reporting.fact_encounter f  ON f.encounter_id = p.encounter_id
JOIN reporting.dim_patient    pt ON pt.patient_key = f.patient_key
WHERE p.encounter_id IN (SELECT encounter_id FROM scope_encounters);
