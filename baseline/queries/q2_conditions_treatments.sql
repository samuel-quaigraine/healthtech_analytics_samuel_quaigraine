-- =====================================================================================
-- File:    baseline/queries/q2_conditions_treatments.sql
-- Purpose: Q2 Conditions and treatments: the most common diagnosis-procedure combinations
--          network-wide, answered against the clinical schema exactly as delivered.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q2_conditions_treatments.sql q2
--          (the harness sets search_path; by hand, prefix: SET search_path TO clinical, public;)
-- Assumptions (as-is baseline: no cleaning, no duplicate removal):
--   - A combination = a diagnosis code and a procedure code recorded on the same visit.
--   - Counted as DISTINCT visits, so a visit with the same pair twice (copied rows, DIA-04) counts once;
--     that is ordinary correctness, not cleaning.
--   - ICD-10 codes are used as stored: the undotted spelling (DIA-01, 15,114 rows at 1×) is NOT merged, so 17
--     conditions appear under two codes. Restoring the dot is a cleaning rule (R-02) for the reporting layer.
--   - All combinations are returned, most common first (no LIMIT: the measurement rules forbid it).
--   - Window: every visit in the extract, no date filter (admissions 2024-09-01 to 2026-08-31 inclusive).
-- =====================================================================================

-- What: for every diagnosis code and procedure code found on the same visit, the number of distinct
--       visits that have both.
-- Why:  the Q2 list ("what conditions and treatments go together"), most frequent first.
SELECT dx.icd10_code,
       dx.icd10_description,
       px.cpt_code,
       px.cpt_description,
       count(DISTINCT dx.encounter_id) AS visits
FROM diagnoses dx
JOIN procedures px ON px.encounter_id = dx.encounter_id
GROUP BY dx.icd10_code, dx.icd10_description, px.cpt_code, px.cpt_description
ORDER BY visits DESC, dx.icd10_code, px.cpt_code;
