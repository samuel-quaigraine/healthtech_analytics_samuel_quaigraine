-- =====================================================================================
-- File:    reporting/queries/from_fact/q2_conditions_treatments.sql
-- Note:    Straight from the fact table, kept for comparison. The live query reads the pre-computed
--          table instead (reporting/queries/q2_conditions_treatments.sql, ADR 0003); both give identical answers.
-- Purpose: Q2 Conditions and treatments: every condition-procedure combination network-wide, with how
--          often it would happen by chance, answered from the reporting star schema.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x reporting reporting/queries/from_fact/q2_conditions_treatments.sql q2_from_fact
-- Rules:   (ADR 0002)
--   - Conditions by their dotted ICD-10 code (20, not 37 spellings: DIA-01); copied diagnosis rows are
--     already dropped (DIA-04).
--   - Counts are DISTINCT VISITS. The bridges' primary keys allow each condition and each procedure at
--     most once per visit, so one row of the bridge join is one visit with that pair: count(*) per pair
--     IS the number of distinct visits, without the large sort count(DISTINCT ...) would need.
--   - Lift = visits together / visits expected if conditions and procedures were paired at random, on
--     the visits that have both a diagnosis and a procedure (same definition as
--     findings/relationships/exports/diagnosis_procedure_pairs.csv). Lift near 1 = chance; only breast
--     cancer + chemotherapy is clearly above it (FLD-46). Shown so a "top combinations" list isn't read
--     as clinical patterns.
-- =====================================================================================

-- What: every condition-procedure pair with visits together, visits with each side, the expected count
--       if random, and the lift, most common first.
-- Why:  the Q2 answer ("what conditions and treatments go together"), with chance made visible.
WITH
-- What: visits per condition-procedure pair (one bridge-join row = one visit, see Rules).
-- Why:  the "visits together" count.
pairs AS (
    SELECT bd.diagnosis_key, bp.procedure_key, count(*) AS visits_together
    FROM reporting.bridge_encounter_diagnosis bd
    JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_id = bd.encounter_id
    GROUP BY bd.diagnosis_key, bp.procedure_key
),
-- What: per condition, the visits that have it AND at least one procedure (a semi-join: keep a row if a
--       match exists, without multiplying it).
-- Why:  one side of the "expected if random" formula, on the visits that can form a pair.
diagnosis_totals AS (
    SELECT bd.diagnosis_key, count(*) AS visits_with_diagnosis
    FROM reporting.bridge_encounter_diagnosis bd
    WHERE bd.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_procedure)
    GROUP BY bd.diagnosis_key
),
-- What: per procedure, the visits that have it AND at least one diagnosis.
-- Why:  the other side of the formula.
procedure_totals AS (
    SELECT bp.procedure_key, count(*) AS visits_with_procedure
    FROM reporting.bridge_encounter_procedure bp
    WHERE bp.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_diagnosis)
    GROUP BY bp.procedure_key
),
-- What: the number of visits with at least one diagnosis and at least one procedure.
-- Why:  the base of the formula: expected = with diagnosis x with procedure / base.
base AS (
    SELECT count(*) AS base_visits
    FROM reporting.fact_encounter f
    WHERE f.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_diagnosis)
      AND f.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_procedure)
)
SELECT dg.icd10_code,
       dg.icd10_description,
       pr.cpt_code,
       pr.cpt_description,
       p.visits_together,
       dt.visits_with_diagnosis,
       pt.visits_with_procedure,
       round(dt.visits_with_diagnosis::numeric * pt.visits_with_procedure / b.base_visits, 1)       AS expected_if_random,
       round(p.visits_together * b.base_visits::numeric
             / (dt.visits_with_diagnosis::numeric * pt.visits_with_procedure), 3)                   AS lift
FROM pairs p
JOIN diagnosis_totals dt          ON dt.diagnosis_key = p.diagnosis_key
JOIN procedure_totals pt          ON pt.procedure_key = p.procedure_key
JOIN reporting.dim_diagnosis dg   ON dg.diagnosis_key = p.diagnosis_key
JOIN reporting.dim_procedure pr   ON pr.procedure_key = p.procedure_key
CROSS JOIN base b
ORDER BY p.visits_together DESC, dg.icd10_code, pr.cpt_code;
