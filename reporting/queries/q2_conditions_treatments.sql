-- =====================================================================================
-- File:    reporting/queries/q2_conditions_treatments.sql
-- Purpose: Q2 Conditions and treatments: every condition-procedure combination network-wide, with how
--          often it would happen by chance, read from the pre-computed table C2.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_12x reporting reporting/queries/q2_conditions_treatments.sql q2
-- Rules:   as reporting/queries/from_fact/q2_conditions_treatments.sql (ADR 0002): dotted codes; counts are
--          distinct visits; lift = visits together / expected if random, on the visits that have both a
--          diagnosis and a procedure. Only breast cancer + chemotherapy is clearly above chance (FLD-46).
--          C2 is rebuilt by every refresh (ADR 0003) and gives exactly the same answer as the fact version.
-- =====================================================================================

-- What: every pair with visits together, visits with each side, expected count if random, and lift,
--       most common first.
-- Why:  the Q2 answer ("what conditions and treatments go together"), with chance made visible.
SELECT dg.icd10_code,
       dg.icd10_description,
       pr.cpt_code,
       pr.cpt_description,
       a.visits_together,
       a.visits_with_diagnosis,
       a.visits_with_procedure,
       round(a.visits_with_diagnosis::numeric * a.visits_with_procedure / a.base_visits, 1)        AS expected_if_random,
       round(a.visits_together * a.base_visits::numeric
             / (a.visits_with_diagnosis::numeric * a.visits_with_procedure), 3)                    AS lift
FROM reporting.agg_condition_treatment_pairs a
JOIN reporting.dim_diagnosis dg ON dg.diagnosis_key = a.diagnosis_key
JOIN reporting.dim_procedure pr ON pr.procedure_key = a.procedure_key
ORDER BY a.visits_together DESC, dg.icd10_code, pr.cpt_code;
