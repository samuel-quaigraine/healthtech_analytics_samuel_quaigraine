-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_patients.sql
-- Purpose: Field reliability of the patients columns: sex vs first name, city vs region,
--          birth vs registration, age vs Paediatrics visits (FLD-01 to FLD-07).
-- Access:  Read-only against clinical. Creates only temporary views, which vanish when the
--          psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_patients.sql
-- Output:  findings/output/field_reliability_patients.txt
--          Result 1: contradictions, check_id | check_description | rows_found.
--          Result 2: signal tests (from _signal_test.sql). Then one crosstab per test.
-- Rules:   Sex mapped with ISO 5218 (1/M/m/Male = M; 2/F/f/Female = F; U and blank = Unknown).
--          Name-implied sex comes from a fixed first-name list; names are evidence only, never used
--          to correct sex. Age in years = (admission date - date of birth) / 365.25.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: the first-name reference list with the sex each name implies (temporary, this session only).
-- Why:  evidence for FLD-01/02: if the sex column means anything, men's names should sit under M.
CREATE TEMP VIEW name_sex (first_name, implied_sex) AS
VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
       ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
       ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
       ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
       ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
       ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
       ('Yaa', 'female'), ('Zuwera', 'female'),
       ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous');

-- What: the city-to-region map: each of the 7 cities sits in exactly one region (temporary).
-- Why:  the reference for FLD-03 and the FLD-04 crosstab.
CREATE TEMP VIEW city_region (city, region) AS
VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
       ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'), ('Ho', 'Volta');

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions (two fields that should agree and don't)
-- -------------------------------------------------------------------------------------

-- What: runs every patients contradiction check, one summary row each.
-- Why:  the counts behind the "contradiction (bug)" verdicts.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts patients whose region is not the region their city is in.
    -- Why:  city and region should agree; same count as PAT-10.
    SELECT 'FLD-03' AS check_id,
           'patients: city not in its stated region (contradiction)' AS check_description,
           count(*) AS rows_found
    FROM patients p
    JOIN city_region cr ON cr.city = p.city
    WHERE p.region <> cr.region

    UNION ALL
    -- What: counts patients born after the date they were registered.
    -- Why:  birth must come before registration; same count as PAT-09.
    SELECT 'FLD-05',
           'patients: date of birth after registration date (contradiction)',
           count(*)
    FROM patients
    WHERE date_of_birth > registered_at

    UNION ALL
    -- What: counts Paediatrics visits (by the visit's specialty) by patients aged 18 or over.
    -- Why:  Paediatrics treats children; adults there mean a wrong age or a wrong specialty.
    SELECT 'FLD-06',
           'patients: Paediatrics visit by a patient aged 18 or over (contradiction)',
           count(*)
    FROM encounters e
    JOIN patients p    ON p.patient_id   = e.patient_id
    JOIN specialties s ON s.specialty_id = e.specialty_id
    WHERE s.specialty_name = 'Paediatrics'
      AND (e.admission_date - p.date_of_birth) / 365.25 >= 18
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Result 2: signal tests (two fields that should be related; are they?)
-- -------------------------------------------------------------------------------------

-- What: every patients pair under test, as (pair ID, group value, category value), one row per record.
-- Why:  _signal_test.sql reads this view to compute chi-square, Cramer's V and the verdict.
CREATE TEMP VIEW tested_pairs AS
-- What: FLD-01: sex after ISO 5218 mapping against name-implied sex (male/female names only).
-- Why:  if sex were reliable, the share of men's names would be far higher under M than under F.
SELECT 'FLD-01' AS check_id,
       'patients: sex (ISO 5218) vs name-implied sex' AS pair,
       CASE WHEN p.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
            WHEN p.sex IN ('F', 'f', 'Female', '2') THEN 'F'
            ELSE 'Unknown' END AS group_value,
       ns.implied_sex AS category_value
FROM patients p
JOIN name_sex ns ON ns.first_name = initcap(lower(trim(p.first_name)))
WHERE ns.implied_sex IN ('male', 'female')
UNION ALL
-- What: FLD-02: each raw sex spelling against name-implied sex.
-- Why:  checks no single spelling (e.g. '1' or 'Male') carries the signal the mapped value lacks.
SELECT 'FLD-02', 'patients: raw sex spelling vs name-implied sex',
       coalesce(p.sex, '(blank)'), ns.implied_sex
FROM patients p
JOIN name_sex ns ON ns.first_name = initcap(lower(trim(p.first_name)))
WHERE ns.implied_sex IN ('male', 'female')
UNION ALL
-- What: FLD-04: city against region.
-- Why:  if region followed city, each city's patients would sit almost entirely in one region.
SELECT 'FLD-04', 'patients: city vs region', p.city, p.region
FROM patients p
UNION ALL
-- What: FLD-07: Paediatrics visit or not against patient under 18 or not.
-- Why:  if specialty and birth date were both right, Paediatrics visits would be mostly children.
SELECT 'FLD-07', 'patients/encounters: Paediatrics visit vs patient under 18',
       CASE WHEN s.specialty_name = 'Paediatrics' THEN 'Paediatrics' ELSE 'other specialties' END,
       CASE WHEN (e.admission_date - p.date_of_birth) / 365.25 < 18 THEN 'under 18' ELSE '18 and over' END
FROM encounters e
JOIN patients p    ON p.patient_id   = e.patient_id
JOIN specialties s ON s.specialty_id = e.specialty_id;

-- What: computes the statistics and verdict for every pair in tested_pairs.
-- Why:  the shared method, kept in one file so every table uses exactly the same maths.
\ir _signal_test.sql

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-01/02 crosstab: for each raw sex spelling and its ISO 5218 mapping, patients with a male
--       name, a female name, an ambiguous name, and the share of male names.
-- Why:  shows the share of men's names is about the same under every sex code.
SELECT coalesce(p.sex, '(blank)')                                AS sex_raw,
       CASE WHEN p.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
            WHEN p.sex IN ('F', 'f', 'Female', '2') THEN 'F'
            ELSE 'Unknown' END                                   AS sex_iso5218,
       count(*) FILTER (WHERE ns.implied_sex = 'male')           AS male_names,
       count(*) FILTER (WHERE ns.implied_sex = 'female')         AS female_names,
       count(*) FILTER (WHERE ns.implied_sex = 'ambiguous')      AS ambiguous_names,
       round(100.0 * count(*) FILTER (WHERE ns.implied_sex = 'male')
             / count(*) FILTER (WHERE ns.implied_sex IN ('male', 'female')), 1) AS pct_male_names
FROM patients p
JOIN name_sex ns ON ns.first_name = initcap(lower(trim(p.first_name)))
GROUP BY 1, 2
ORDER BY 2, 1;

-- What: FLD-04 crosstab: for each city, the share of its patients in its correct region and the
--       smallest and largest share in any one region.
-- Why:  if region followed city the correct-region share would be near 100%; about 10% means 1 in 10.
WITH per_region AS (
    SELECT p.city, p.region, count(*) AS patients,
           100.0 * count(*) / sum(count(*)) OVER (PARTITION BY p.city) AS pct_of_city
    FROM patients p
    GROUP BY p.city, p.region
)
SELECT pr.city,
       sum(pr.patients)                                                   AS patients,
       cr.region                                                          AS correct_region,
       round(max(pr.pct_of_city) FILTER (WHERE pr.region = cr.region), 1) AS pct_in_correct_region,
       round(min(pr.pct_of_city), 1)                                      AS lowest_pct_any_region,
       round(max(pr.pct_of_city), 1)                                      AS highest_pct_any_region,
       count(DISTINCT pr.region)                                          AS regions_seen
FROM per_region pr
JOIN city_region cr ON cr.city = pr.city
GROUP BY pr.city, cr.region
ORDER BY pr.city;

-- What: FLD-06/07 crosstab: visits by Paediatrics or not, and patient under 18 or not.
-- Why:  if Paediatrics treated children, its share of under-18s would be far above other specialties'.
SELECT CASE WHEN s.specialty_name = 'Paediatrics' THEN 'Paediatrics' ELSE 'other specialties' END AS specialty,
       count(*)                                                                    AS visits,
       count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 < 18)  AS under_18,
       count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 >= 18) AS aged_18_and_over,
       round(100.0 * count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 < 18)
             / count(*), 1)                                                        AS pct_under_18
FROM encounters e
JOIN patients p    ON p.patient_id   = e.patient_id
JOIN specialties s ON s.specialty_id = e.specialty_id
GROUP BY 1
ORDER BY 1;
