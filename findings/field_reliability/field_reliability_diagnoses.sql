-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_diagnoses.sql
-- Purpose: Field reliability of the diagnoses columns: code vs description, code vs patient sex
--          and age, code vs visit type, primary flag, diagnosis dates (FLD-28 to FLD-38).
-- Access:  Read-only against clinical. Creates only temporary views, which vanish when the
--          psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_diagnoses.sql
-- Output:  findings/output/field_reliability_diagnoses.txt
--          Result 1: contradictions. Result 2: signal tests (from _signal_test.sql). Then crosstabs.
-- Rules:   Clean code = dot restored after the 3rd character when longer than 3 and undotted.
--          Sex mapped with ISO 5218; name-implied sex from a fixed first-name list (evidence only).
--          Age in years = (admission date - date of birth) / 365.25.
--          Signal tests count each visit-and-code once, so copied rows can't inflate them.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: each visit's distinct conditions by clean code, with the description (temporary view).
-- Why:  every test below compares conditions per visit; copies and undotted spellings count once.
CREATE TEMP VIEW visit_codes AS
SELECT DISTINCT encounter_id,
       CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
            THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
            ELSE icd10_code END AS clean_code,
       icd10_description
FROM diagnoses;

-- What: the first-name reference list with the sex each name implies (temporary view).
-- Why:  independent evidence for FLD-32, since the sex column itself carries no information (FLD-01).
CREATE TEMP VIEW name_sex (first_name, implied_sex) AS
VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
       ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
       ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
       ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
       ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
       ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
       ('Yaa', 'female'), ('Zuwera', 'female'),
       ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous');

-- What: each visit-and-condition with the patient's age at admission and first name (temporary view).
-- Why:  the sex and age tests all need the patient behind the condition.
CREATE TEMP VIEW visit_codes_patient AS
SELECT vc.encounter_id, vc.clean_code, e.visit_type, p.sex, p.first_name,
       (e.admission_date - p.date_of_birth) / 365.25 AS age_years
FROM visit_codes vc
JOIN encounters e ON e.encounter_id = vc.encounter_id
JOIN patients p   ON p.patient_id   = e.patient_id;

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions
-- -------------------------------------------------------------------------------------

-- What: runs every diagnoses contradiction check, one summary row each (counted on raw rows, as DIA-xx).
-- Why:  the counts behind the contradiction verdicts.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts clean codes that carry more than one description.
    -- Why:  code and description should be one-to-one; same count as DIA-03.
    SELECT 'FLD-28' AS check_id,
           'diagnoses: clean code with more than one description (contradiction)' AS check_description,
           count(*) AS rows_found
    FROM (SELECT clean_code FROM visit_codes GROUP BY clean_code
          HAVING count(DISTINCT icd10_description) > 1) x

    UNION ALL
    -- What: counts O80 (delivery) diagnosis rows on patients coded male (ISO 5218).
    -- Why:  a delivery on a man is impossible; same count as DIA-12.
    SELECT 'FLD-30',
           'diagnoses: O80 (delivery) on a patient coded male (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code = 'O80' AND p.sex IN ('M', 'm', 'Male', '1')

    UNION ALL
    -- What: counts C50.911 (right female breast cancer) rows on patients coded male.
    -- Why:  the code itself says female; same count as DIA-13.
    SELECT 'FLD-31',
           'diagnoses: C50.911 (female breast cancer) on a patient coded male (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code IN ('C50.911', 'C50911') AND p.sex IN ('M', 'm', 'Male', '1')

    UNION ALL
    -- What: counts O80 rows on patients under 10 or over 60 at admission.
    -- Why:  childbirth at those ages is implausible; same count as DIA-14.
    SELECT 'FLD-33',
           'diagnoses: O80 (delivery) on a patient under 10 or over 60 (implausible)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code = 'O80'
      AND ((e.admission_date - p.date_of_birth) / 365.25 < 10
           OR (e.admission_date - p.date_of_birth) / 365.25 > 60)

    UNION ALL
    -- What: counts Z38.00 (newborn) rows on patients over 1 year old at admission.
    -- Why:  a newborn code only fits a baby; same count as DIA-15.
    SELECT 'FLD-34',
           'diagnoses: Z38.00 (newborn) on a patient over 1 year old (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code IN ('Z38.00', 'Z3800')
      AND (e.admission_date - p.date_of_birth) / 365.25 > 1

    UNION ALL
    -- What: counts visits with diagnoses whose number of primary diagnoses is not exactly one.
    -- Why:  "the" main condition must be one; same count as DIA-06 (no visit has zero).
    SELECT 'FLD-37',
           'diagnoses: visit without exactly one primary diagnosis (contradiction)',
           count(*)
    FROM (SELECT encounter_id FROM diagnoses
          GROUP BY encounter_id HAVING count(*) FILTER (WHERE is_primary) <> 1) x

    UNION ALL
    -- What: counts diagnoses dated outside their visit's admission-discharge dates.
    -- Why:  same count as DIA-10; all sit on visits with reversed dates (ENC-10).
    SELECT 'FLD-38',
           'diagnoses: diagnosed outside the visit dates (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    WHERE d.diagnosed_at < e.admission_date OR d.diagnosed_at > e.discharge_date
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Result 2: signal tests
-- -------------------------------------------------------------------------------------

-- What: every diagnoses pair under test, as (pair ID, group value, category value).
-- Why:  _signal_test.sql reads this view to compute chi-square, Cramer's V and the verdict.
CREATE TEMP VIEW tested_pairs AS
-- What: FLD-29: clean code against description.
-- Why:  should be a perfect match (V = 1): a positive control for the diagnosis columns.
SELECT 'FLD-29' AS check_id,
       'diagnoses: clean code vs description' AS pair,
       clean_code AS group_value,
       icd10_description AS category_value
FROM visit_codes
UNION ALL
-- What: FLD-32: female-only codes (O80, C50.911) vs all other codes, against name-implied sex.
-- Why:  sex itself is noise (FLD-01), so names are the independent evidence: if the codes respected
--       the patient, female-only codes would rarely land on patients with men's names.
SELECT 'FLD-32', 'diagnoses: female-only codes vs name-implied sex',
       CASE WHEN v.clean_code IN ('O80', 'C50.911') THEN 'female-only code' ELSE 'other codes' END,
       ns.implied_sex
FROM visit_codes_patient v
JOIN name_sex ns ON ns.first_name = initcap(lower(trim(v.first_name)))
WHERE ns.implied_sex IN ('male', 'female')
UNION ALL
-- What: FLD-35: age-specific codes (Z38.00 newborn, O80 delivery) vs other codes, against age band.
-- Why:  if codes respected age, Z38.00 would sit almost entirely under 1 and O80 between 15 and 50.
SELECT 'FLD-35', 'diagnoses: age-specific codes vs patient age band',
       CASE WHEN clean_code = 'Z38.00' THEN 'Z38.00 newborn'
            WHEN clean_code = 'O80'    THEN 'O80 delivery'
            ELSE 'other codes' END,
       CASE WHEN age_years < 1  THEN 'under 1'
            WHEN age_years < 15 THEN '1-14'
            WHEN age_years < 50 THEN '15-49'
            ELSE '50 and over' END
FROM visit_codes_patient
UNION ALL
-- What: FLD-36: clean code against visit type.
-- Why:  appendicitis, femur fracture or heart failure should lean inpatient or emergency; no difference
--       means codes ignore the kind of visit.
SELECT 'FLD-36', 'diagnoses: code vs visit type', vc.clean_code, e.visit_type
FROM visit_codes vc
JOIN encounters e ON e.encounter_id = vc.encounter_id;

-- What: computes the statistics and verdict for every pair in tested_pairs.
-- Why:  the shared method, kept in one file so every table uses exactly the same maths.
\ir _signal_test.sql

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-32 crosstab: share of men's names among patients with a female-only code vs other codes.
-- Why:  shows whether delivery and female breast cancer land on men's names as often as anything else.
SELECT CASE WHEN v.clean_code IN ('O80', 'C50.911') THEN v.clean_code ELSE 'other codes' END AS code,
       count(*) FILTER (WHERE ns.implied_sex = 'male')   AS male_names,
       count(*) FILTER (WHERE ns.implied_sex = 'female') AS female_names,
       round(100.0 * count(*) FILTER (WHERE ns.implied_sex = 'male')
             / count(*) FILTER (WHERE ns.implied_sex IN ('male', 'female')), 1) AS pct_male_names
FROM visit_codes_patient v
JOIN name_sex ns ON ns.first_name = initcap(lower(trim(v.first_name)))
GROUP BY 1
ORDER BY 1;

-- What: FLD-35 crosstab: age-band shares for Z38.00, O80 and all other codes.
-- Why:  shows whether newborn and delivery codes sit at the ages they belong to.
SELECT CASE WHEN clean_code IN ('Z38.00', 'O80') THEN clean_code ELSE 'other codes' END AS code,
       count(*)                                                                             AS visit_codes,
       round(100.0 * count(*) FILTER (WHERE age_years < 1) / count(*), 1)                   AS pct_under_1,
       round(100.0 * count(*) FILTER (WHERE age_years >= 1  AND age_years < 15) / count(*), 1) AS pct_1_14,
       round(100.0 * count(*) FILTER (WHERE age_years >= 15 AND age_years < 50) / count(*), 1) AS pct_15_49,
       round(100.0 * count(*) FILTER (WHERE age_years >= 50) / count(*), 1)                 AS pct_50_plus
FROM visit_codes_patient
GROUP BY 1
ORDER BY 1;

-- What: FLD-36 crosstab: for each condition, the share of its visits that are inpatient, emergency
--       and outpatient.
-- Why:  shows whether acute conditions (appendicitis, fracture, stroke) lean towards inpatient care.
SELECT vc.clean_code,
       min(vc.icd10_description) AS description,
       count(*)                  AS visits,
       round(100.0 * count(*) FILTER (WHERE e.visit_type = 'inpatient')  / count(*), 1) AS pct_inpatient,
       round(100.0 * count(*) FILTER (WHERE e.visit_type = 'emergency')  / count(*), 1) AS pct_emergency,
       round(100.0 * count(*) FILTER (WHERE e.visit_type = 'outpatient') / count(*), 1) AS pct_outpatient
FROM visit_codes vc
JOIN encounters e ON e.encounter_id = vc.encounter_id
GROUP BY vc.clean_code
ORDER BY vc.clean_code;
