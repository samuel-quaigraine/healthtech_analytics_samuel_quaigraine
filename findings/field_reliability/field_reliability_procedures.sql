-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_procedures.sql
-- Purpose: Field reliability of the procedures columns: CPT vs visit type, vs patient sex, vs the
--          diagnoses on the same visit; performing vs visit provider (FLD-39 to FLD-46).
-- Access:  Read-only against clinical. Creates only temporary views, which vanish when the
--          psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_procedures.sql
-- Output:  findings/output/field_reliability_procedures.txt
--          Result 1: contradictions. Result 2: signal tests (from _signal_test.sql). Then crosstabs.
-- Rules:   Clean code = ICD-10 dot restored. Sex mapped with ISO 5218; name-implied sex from a fixed
--          first-name list (evidence only). Signal tests count each visit-and-code once.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: each visit's distinct procedures, and each visit's distinct conditions by clean code
--       (temporary views).
-- Why:  every test compares codes per visit; copies count once.
CREATE TEMP VIEW visit_procedures AS
SELECT DISTINCT encounter_id, cpt_code FROM procedures;

CREATE TEMP VIEW visit_diagnoses AS
SELECT DISTINCT encounter_id,
       CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
            THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
            ELSE icd10_code END AS clean_code
FROM diagnoses;

-- What: the first-name reference list with the sex each name implies (temporary view).
-- Why:  independent evidence for FLD-41, since the sex column itself carries no information (FLD-01).
CREATE TEMP VIEW name_sex (first_name, implied_sex) AS
VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
       ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
       ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
       ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
       ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
       ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
       ('Yaa', 'female'), ('Zuwera', 'female'),
       ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous');

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions
-- -------------------------------------------------------------------------------------

-- What: runs every procedures contradiction check, one summary row each.
-- Why:  the counts behind the contradiction verdicts.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts obstetric delivery procedures (59400) on patients coded male (ISO 5218).
    -- Why:  impossible if both fields were right; same count as PRC-10.
    SELECT 'FLD-40' AS check_id,
           'procedures: 59400 (obstetric delivery) on a patient coded male (contradiction)' AS check_description,
           count(*) AS rows_found
    FROM procedures pr
    JOIN encounters e ON e.encounter_id = pr.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE pr.cpt_code = '59400' AND p.sex IN ('M', 'm', 'Male', '1')

    UNION ALL
    -- What: counts procedures by someone other than the visit's provider, where that provider is known.
    -- Why:  PRC-08 counts the mismatches overall; this tests whether any are on known-provider visits.
    SELECT 'FLD-42',
           'procedures: performing provider differs from a KNOWN visit provider (contradiction)',
           count(*)
    FROM procedures pr
    JOIN encounters e ON e.encounter_id = pr.encounter_id
    JOIN providers v  ON v.provider_id  = e.provider_id
    WHERE pr.provider_id <> e.provider_id

    UNION ALL
    -- What: counts appendectomies (44970) on visits with no appendicitis diagnosis (K35.80).
    -- Why:  an appendectomy should come with appendicitis; a clinical consistency test.
    SELECT 'FLD-44',
           'procedures: appendectomy (44970) on a visit with no appendicitis diagnosis (implausible)',
           count(*)
    FROM procedures pr
    WHERE pr.cpt_code = '44970'
      AND NOT EXISTS (SELECT 1 FROM visit_diagnoses d
                      WHERE d.encounter_id = pr.encounter_id AND d.clean_code = 'K35.80')

    UNION ALL
    -- What: counts obstetric delivery procedures (59400) on visits with no delivery diagnosis (O80).
    -- Why:  obstetric delivery care should come with a delivery diagnosis.
    SELECT 'FLD-45',
           'procedures: obstetric delivery (59400) on a visit with no delivery diagnosis (implausible)',
           count(*)
    FROM procedures pr
    WHERE pr.cpt_code = '59400'
      AND NOT EXISTS (SELECT 1 FROM visit_diagnoses d
                      WHERE d.encounter_id = pr.encounter_id AND d.clean_code = 'O80')
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Result 2: signal tests
-- -------------------------------------------------------------------------------------

-- What: every procedures pair under test, as (pair ID, group value, category value).
-- Why:  _signal_test.sql reads this view to compute chi-square, Cramer's V and the verdict.
CREATE TEMP VIEW tested_pairs AS
-- What: FLD-39: procedure code against visit type.
-- Why:  hip replacements and intubations should lean inpatient/emergency, office visits outpatient.
SELECT 'FLD-39' AS check_id,
       'procedures: CPT code vs visit type' AS pair,
       vp.cpt_code AS group_value,
       e.visit_type AS category_value
FROM visit_procedures vp
JOIN encounters e ON e.encounter_id = vp.encounter_id
UNION ALL
-- What: FLD-41: obstetric delivery (59400) vs other procedures, against name-implied sex.
-- Why:  as FLD-32: tests whether the procedure itself ignores the patient's sex.
SELECT 'FLD-41', 'procedures: obstetric delivery (59400) vs name-implied sex',
       CASE WHEN vp.cpt_code = '59400' THEN '59400 obstetric delivery' ELSE 'other procedures' END,
       ns.implied_sex
FROM visit_procedures vp
JOIN encounters e ON e.encounter_id = vp.encounter_id
JOIN patients p   ON p.patient_id   = e.patient_id
JOIN name_sex ns  ON ns.first_name  = initcap(lower(trim(p.first_name)))
WHERE ns.implied_sex IN ('male', 'female')
UNION ALL
-- What: FLD-43: visit provider against performing provider, known visit providers.
-- Why:  should be a near-perfect link; a positive control for the provider columns.
SELECT 'FLD-43', 'procedures: visit provider vs performing provider (known visit providers)',
       e.provider_id::text, pr.provider_id::text
FROM procedures pr
JOIN encounters e ON e.encounter_id = pr.encounter_id
JOIN providers v  ON v.provider_id  = e.provider_id
UNION ALL
-- What: FLD-46: condition against procedure, one row per distinct visit-condition-procedure.
-- Why:  Q2's question as a single test: do conditions and treatments go together at all?
SELECT 'FLD-46', 'procedures/diagnoses: condition vs procedure on the same visit',
       d.clean_code, vp.cpt_code
FROM visit_diagnoses d
JOIN visit_procedures vp ON vp.encounter_id = d.encounter_id;

-- What: computes the statistics and verdict for every pair in tested_pairs.
-- Why:  the shared method, kept in one file so every table uses exactly the same maths.
\ir _signal_test.sql

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-41 crosstab: share of men's names among patients receiving 59400 vs any other procedure.
-- Why:  shows whether obstetric delivery care lands on men's names as often as any other procedure.
SELECT CASE WHEN vp.cpt_code = '59400' THEN '59400 obstetric delivery' ELSE 'other procedures' END AS procedure_group,
       count(*) FILTER (WHERE ns.implied_sex = 'male')   AS male_names,
       count(*) FILTER (WHERE ns.implied_sex = 'female') AS female_names,
       round(100.0 * count(*) FILTER (WHERE ns.implied_sex = 'male')
             / count(*) FILTER (WHERE ns.implied_sex IN ('male', 'female')), 1) AS pct_male_names
FROM visit_procedures vp
JOIN encounters e ON e.encounter_id = vp.encounter_id
JOIN patients p   ON p.patient_id   = e.patient_id
JOIN name_sex ns  ON ns.first_name  = initcap(lower(trim(p.first_name)))
GROUP BY 1
ORDER BY 1;

-- What: FLD-44/45/46 detail: lift for pairs that should go together clinically, and the share of each
--       procedure's visits that carry the matching diagnosis.
-- Why:  if codes were clinically linked these pairs would have lift far above 1; near 1 = chance.
WITH
-- What: the visits that have both a diagnosis and a procedure, and per-code counts within them.
-- Why:  the same base as diagnosis_procedure_pairs.csv, so the lifts match that export.
base AS (SELECT encounter_id FROM visit_diagnoses INTERSECT SELECT encounter_id FROM visit_procedures),
base_n AS (SELECT count(*) AS n FROM base),
dx_counts AS (SELECT clean_code, count(*) AS n FROM visit_diagnoses
              WHERE encounter_id IN (SELECT encounter_id FROM base) GROUP BY clean_code),
px_counts AS (SELECT cpt_code, count(*) AS n FROM visit_procedures
              WHERE encounter_id IN (SELECT encounter_id FROM base) GROUP BY cpt_code),
pair_counts AS (SELECT d.clean_code, p.cpt_code, count(*) AS n
                FROM visit_diagnoses d JOIN visit_procedures p USING (encounter_id)
                GROUP BY d.clean_code, p.cpt_code),
-- What: the clinically expected pairs to examine.
-- Why:  each is a condition and the procedure that treats or investigates it.
expected_pairs (clean_code, cpt_code, meaning) AS (
    VALUES ('K35.80',   '44970', 'appendicitis + appendectomy'),
           ('O80',      '59400', 'delivery + obstetric delivery care'),
           ('S72.001A', '27130', 'femur fracture + hip replacement'),
           ('J18.9',    '71046', 'pneumonia + chest X-ray'),
           ('I63.9',    '93000', 'stroke + ECG'),
           ('F32.9',    '90837', 'depression + psychotherapy'),
           ('C50.911',  '96413', 'breast cancer + chemotherapy')
)
SELECT ep.meaning,
       ep.clean_code,
       ep.cpt_code,
       pc.n                                              AS visits_together,
       px.n                                              AS visits_with_procedure,
       round(100.0 * pc.n / px.n, 1)                     AS pct_of_procedure_visits_with_diagnosis,
       round(pc.n / (dx.n::numeric * px.n / b.n), 3)     AS lift
FROM expected_pairs ep
JOIN pair_counts pc ON pc.clean_code = ep.clean_code AND pc.cpt_code = ep.cpt_code
JOIN dx_counts dx   ON dx.clean_code = ep.clean_code
JOIN px_counts px   ON px.cpt_code   = ep.cpt_code
CROSS JOIN base_n b
ORDER BY lift DESC;
