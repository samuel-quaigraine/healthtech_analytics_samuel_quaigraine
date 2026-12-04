-- =====================================================================================
-- File:    findings/diagnoses/diagnoses_checks.sql
-- Purpose: Data quality checks DIA-01 to DIA-17 on clinical.diagnoses.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/diagnoses/diagnoses_checks.sql
-- Output:  findings/output/diagnoses_checks.txt (feeds diagnoses_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- Rules:   Clean code = dot restored after the 3rd character when the code is longer than 3
--          characters and has no dot (I639 -> I63.9).
--          Sex mapped with ISO 5218 (1/M/m/Male = M; 2/F/f/Female = F; U and blank = Unknown).
--          Age in years = (admission date - date of birth) / 365.25, so "over 60" means past the
--          60th birthday.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table, one row per check, copied into diagnoses_findings.md.
WITH
-- What: every diagnosis with its clean code (dot restored).
-- Why:  I63.9 and I639 are the same condition; every comparison below uses the clean code.
clean AS (
    SELECT d.*,
           CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
                THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
                ELSE icd10_code END AS clean_code
    FROM diagnoses d
),
-- What: the diagnoses again with exact duplicate rows removed (rows identical apart from their ID).
-- Why:  shows how many "more than one primary" visits are explained by duplicates alone (DIA-07).
deduplicated AS (
    SELECT DISTINCT encounter_id, icd10_code, icd10_description, is_primary, diagnosed_at
    FROM diagnoses
),
-- What: every diagnosis joined to its visit and patient, with the patient's sex mapped (ISO 5218)
--       and their age in years at admission.
-- Why:  needed for the sex and age plausibility checks (DIA-12 to DIA-15).
with_patient AS (
    SELECT c.clean_code,
           CASE WHEN p.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                WHEN p.sex IN ('F', 'f', 'Female', '2') THEN 'F'
                ELSE 'Unknown' END                             AS sex_clean,
           (e.admission_date - p.date_of_birth) / 365.25       AS age_years
    FROM clean c
    JOIN encounters e ON e.encounter_id = c.encounter_id
    JOIN patients   p ON p.patient_id   = e.patient_id
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts codes stored without their dot.
    -- Why:  the undotted form splits one condition into two in Q2 unless the dot is restored.
    SELECT 'DIA-01' AS check_id,
           'ICD-10 code stored without its dot (rows)' AS check_description,
           count(*) AS rows_found
    FROM clean
    WHERE clean_code <> icd10_code

    UNION ALL
    -- What: counts extra spellings: distinct codes as stored minus distinct clean codes.
    -- Why:  each extra spelling is a condition that would appear twice in Q2.
    SELECT 'DIA-02',
           'Extra code spellings (distinct stored codes minus distinct clean codes)',
           count(DISTINCT icd10_code) - count(DISTINCT clean_code)
    FROM clean

    UNION ALL
    -- What: counts clean codes that carry more than one description.
    -- Why:  if 0, code and description agree one-to-one and either can label a condition.
    SELECT 'DIA-03',
           'Clean code with more than one description',
           count(*)
    FROM (SELECT clean_code FROM clean GROUP BY clean_code
          HAVING count(DISTINCT icd10_description) > 1) AS x

    UNION ALL
    -- What: counts extra copies of rows identical apart from diagnosis_id.
    -- Why:  a copied diagnosis double-counts its pairs in Q2.
    SELECT 'DIA-04',
           'Exact duplicate rows (identical apart from diagnosis_id), extra rows',
           count(*) - count(DISTINCT (encounter_id, icd10_code, icd10_description, is_primary, diagnosed_at))
    FROM diagnoses

    UNION ALL
    -- What: counts extra rows that repeat a clean code already on the same visit.
    -- Why:  checks whether the undotted spelling adds repeats beyond the exact duplicates (DIA-04).
    SELECT 'DIA-05',
           'Same clean code repeated on a visit, extra rows',
           count(*) - count(DISTINCT (encounter_id, clean_code))
    FROM clean

    UNION ALL
    -- What: counts visits with more than one diagnosis marked primary.
    -- Why:  "the" reason for a visit must be one condition; several primaries make it ambiguous.
    SELECT 'DIA-06',
           'Visits with more than one primary diagnosis',
           count(*)
    FROM (SELECT encounter_id FROM diagnoses WHERE is_primary
          GROUP BY encounter_id HAVING count(*) > 1) AS x

    UNION ALL
    -- What: the same as DIA-06 after removing exact duplicate rows.
    -- Why:  separates visits that are only duplicated from visits with genuinely different primaries.
    SELECT 'DIA-07',
           'Visits with more than one primary diagnosis, after removing exact duplicates',
           count(*)
    FROM (SELECT encounter_id FROM deduplicated WHERE is_primary
          GROUP BY encounter_id HAVING count(*) > 1) AS x

    UNION ALL
    -- What: counts visits that have diagnoses but none marked primary.
    -- Why:  such a visit would have no main condition to report.
    SELECT 'DIA-08',
           'Visits with diagnoses but no primary diagnosis',
           count(*)
    FROM (SELECT encounter_id FROM diagnoses
          GROUP BY encounter_id HAVING count(*) FILTER (WHERE is_primary) = 0) AS x

    UNION ALL
    -- What: counts diagnoses whose visit doesn't exist (anti-join: rows with no match in the other table).
    -- Why:  an orphan diagnosis can't be paired with procedures (Q2).
    SELECT 'DIA-09',
           'encounter_id not in encounters (orphan diagnoses)',
           count(*)
    FROM diagnoses d
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = d.encounter_id)

    UNION ALL
    -- What: counts diagnoses dated before their visit's admission or after its discharge.
    -- Why:  a diagnosis outside its visit may belong to another visit (Q2 pairing).
    SELECT 'DIA-10',
           'Diagnosed outside the visit''s admission-discharge dates',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    WHERE d.diagnosed_at < e.admission_date OR d.diagnosed_at > e.discharge_date

    UNION ALL
    -- What: counts visits with no diagnosis at all (anti-join from encounters).
    -- Why:  a visit with no condition can't take part in Q2; the relationships topic asks why.
    SELECT 'DIA-11',
           'Visits with no diagnosis',
           count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM diagnoses d WHERE d.encounter_id = e.encounter_id)

    UNION ALL
    -- What: counts O80 (full-term delivery) diagnoses on patients coded male.
    -- Why:  impossible if both fields were right; shows whether the code or the sex is unreliable.
    SELECT 'DIA-12',
           'O80 (delivery) on a patient coded male (ISO 5218)',
           count(*)
    FROM with_patient
    WHERE clean_code = 'O80' AND sex_clean = 'M'

    UNION ALL
    -- What: counts C50.911 (cancer of the right FEMALE breast) on patients coded male.
    -- Why:  the code itself says female; a male patient means the code or the sex is wrong.
    SELECT 'DIA-13',
           'C50.911 (female breast cancer) on a patient coded male (ISO 5218)',
           count(*)
    FROM with_patient
    WHERE clean_code = 'C50.911' AND sex_clean = 'M'

    UNION ALL
    -- What: counts O80 (delivery) on patients under 10 or over 60 at admission.
    -- Why:  childbirth at those ages is implausible; tests whether codes respect age. The cutoffs are wide
    --       on purpose: they flag only births no clinician would accept, not merely unusual ones.
    SELECT 'DIA-14',
           'O80 (delivery) on a patient aged under 10 or over 60',
           count(*)
    FROM with_patient
    WHERE clean_code = 'O80' AND (age_years < 10 OR age_years > 60)

    UNION ALL
    -- What: counts Z38.00 (newborn, delivered vaginally) on patients over 1 year old at admission.
    -- Why:  a newborn code only fits a baby; tests whether codes respect age.
    SELECT 'DIA-15',
           'Z38.00 (newborn) on a patient over 1 year old',
           count(*)
    FROM with_patient
    WHERE clean_code = 'Z38.00' AND age_years > 1

    UNION ALL
    -- What: counts rows missing the code, description, primary flag or diagnosis date.
    -- Why:  a diagnosis missing any of these can't be used in Q2 or the checks above.
    SELECT 'DIA-16',
           'Code, description, is_primary or diagnosed_at missing or blank',
           count(*)
    FROM diagnoses
    WHERE coalesce(trim(icd10_code), '') = '' OR coalesce(trim(icd10_description), '') = ''
       OR is_primary IS NULL OR diagnosed_at IS NULL

    UNION ALL
    -- What: counts clean codes that don't look like ICD-10 (a letter, two digits, then optionally a dot
    --       and 1 to 4 letters or digits).
    -- Why:  catches typing errors that the dot fix wouldn't repair.
    SELECT 'DIA-17',
           'Clean code not in ICD-10 shape (letter, 2 digits, optional dot + 1-4 characters)',
           count(*)
    FROM clean
    WHERE clean_code !~ '^[A-Z][0-9]{2}(\.[0-9A-Z]{1,4})?$'
) AS summary
ORDER BY check_id;

-- What: the 20 clean codes with how many rows were stored with and without the dot.
-- Why:  explains DIA-01 and DIA-02: how many of the conditions have an undotted spelling.
SELECT CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
            THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
            ELSE icd10_code END                                       AS clean_code,
       count(DISTINCT icd10_code)                                     AS spellings,
       count(*) FILTER (WHERE icd10_code !~ '\.' AND length(icd10_code) > 3) AS rows_without_dot,
       count(*)                                                       AS rows_total
FROM diagnoses
GROUP BY 1
ORDER BY 1;

-- What: the multiple-primary visits (DIA-06), counted before and after removing duplicates, with rows.
-- Why:  explains DIA-06 and DIA-07: most multiple primaries are just copied rows.
SELECT 'before removing duplicates' AS stage, count(*) AS visits, sum(n) AS primary_rows
FROM (SELECT encounter_id, count(*) AS n FROM diagnoses WHERE is_primary
      GROUP BY encounter_id HAVING count(*) > 1) x
UNION ALL
SELECT 'after removing exact duplicates', count(*), sum(n)
FROM (SELECT encounter_id, count(*) AS n
      FROM (SELECT DISTINCT encounter_id, icd10_code, icd10_description, is_primary, diagnosed_at
            FROM diagnoses) d
      WHERE is_primary
      GROUP BY encounter_id HAVING count(*) > 1) x;

-- What: the diagnoses dated outside their visit (DIA-10), split by whether the visit's own dates are
--       reversed (discharged before admitted, ENC-10).
-- Why:  shows whether the diagnosis date is wrong or the visit's dates are.
SELECT CASE WHEN e.discharge_date < e.admission_date THEN 'visit discharged before admitted (ENC-10)'
            ELSE 'visit dates in normal order' END AS visit_dates,
       count(*) AS diagnoses_outside_visit
FROM diagnoses d
JOIN encounters e ON e.encounter_id = d.encounter_id
WHERE d.diagnosed_at < e.admission_date OR d.diagnosed_at > e.discharge_date
GROUP BY 1;

-- What: for the sex- and age-specific codes, the split by mapped sex and the share of implausible ages.
-- Why:  context for DIA-12 to DIA-15: if O80 lands on men about as often as on women, the codes
--       ignore sex entirely (tested formally in field reliability, FLD-32).
SELECT clean_code,
       count(*)                                         AS diagnoses,
       count(*) FILTER (WHERE sex_clean = 'M')          AS on_male,
       count(*) FILTER (WHERE sex_clean = 'F')          AS on_female,
       count(*) FILTER (WHERE sex_clean = 'Unknown')    AS on_unknown,
       round(100.0 * count(*) FILTER (WHERE sex_clean = 'M') / count(*), 1) AS pct_male
FROM (SELECT CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                  THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                  ELSE d.icd10_code END AS clean_code,
             CASE WHEN p.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                  WHEN p.sex IN ('F', 'f', 'Female', '2') THEN 'F'
                  ELSE 'Unknown' END AS sex_clean
      FROM diagnoses d
      JOIN encounters e ON e.encounter_id = d.encounter_id
      JOIN patients   p ON p.patient_id   = e.patient_id) x
WHERE clean_code IN ('O80', 'C50.911', 'Z38.00')
GROUP BY clean_code
ORDER BY clean_code;

-- What: the same counts using the sex values M, m and Male only (without the ISO 5218 code '1').
-- Why:  shows how much mapping the ISO 5218 code adds to the counts.
SELECT count(*) FILTER (WHERE clean_code = 'O80'     AND sex IN ('M', 'm', 'Male')) AS o80_male_without_iso,
       count(*) FILTER (WHERE clean_code = 'C50.911' AND sex IN ('M', 'm', 'Male')) AS c50911_male_without_iso
FROM (SELECT CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                  THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                  ELSE d.icd10_code END AS clean_code,
             p.sex
      FROM diagnoses d
      JOIN encounters e ON e.encounter_id = d.encounter_id
      JOIN patients   p ON p.patient_id   = e.patient_id) x;
