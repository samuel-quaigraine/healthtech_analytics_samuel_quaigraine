-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_checks.sql
-- Purpose: Field reliability checks FLD-xx: can each column be trusted? Tests pairs of fields that
--          should agree (contradiction) or should be related (signal), table by table.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_checks.sql
-- Output:  findings/output/field_reliability_checks.txt (feeds field_reliability_findings.md)
--          Result 1: contradiction counts, check_id | check_description | rows_found.
--          Result 2: signal tests, one row per pair: rows tested, Cramer's V, largest deviation, verdict.
--          Then one crosstab per signal test.
-- Rules:   Sex mapped with ISO 5218 (1/M/m/Male = M; 2/F/f/Female = F; U and blank = Unknown).
--          Name-implied sex from a fixed reference list of first names (male / female / ambiguous);
--          names are used ONLY as evidence about the sex column, never to correct it.
--          Age in years = (admission date - date of birth) / 365.25.
--          Signal test: crosstab of field A (groups) against field B (categories). For each cell,
--          the group's share of category B is compared with B's overall share. Cramer's V (0 = no
--          link, 1 = one field fully decides the other) comes from the chi-square statistic:
--          V = sqrt(chi-square / (rows * (min(groups, categories) - 1))).
--          "No signal" = V below 0.05 AND every group within 3 percentage points of the overall share.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions (two fields that should agree and don't)
-- -------------------------------------------------------------------------------------

-- What: runs every contradiction check and returns one summary row per check, sorted by check ID.
-- Why:  the counts behind the "contradiction (bug)" verdicts in field_reliability_findings.md.
WITH
-- What: the city-to-region map: each of the 7 cities sits in exactly one region.
-- Why:  the reference for FLD-03.
city_region (city, region) AS (
    VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
           ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'), ('Ho', 'Volta')
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts patients whose region is not the region their city is in.
    -- Why:  patients: city and region should agree; same count as PAT-10.
    SELECT 'FLD-03' AS check_id,
           'patients: city not in its stated region (contradiction)' AS check_description,
           count(*) AS rows_found
    FROM patients p
    JOIN city_region cr ON cr.city = p.city
    WHERE p.region <> cr.region

    UNION ALL
    -- What: counts patients born after the date they were registered.
    -- Why:  patients: birth must come before registration; same count as PAT-09.
    SELECT 'FLD-05',
           'patients: date of birth after registration date (contradiction)',
           count(*)
    FROM patients
    WHERE date_of_birth > registered_at

    UNION ALL
    -- What: counts Paediatrics visits (by the visit's specialty) by patients aged 18 or over.
    -- Why:  patients/encounters: Paediatrics treats children; adults there mean a wrong age or specialty.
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

-- What: for every pair under test, the crosstab statistics: rows tested, number of groups and
--       categories, chi-square, Cramer's V, the largest gap between a group's share and the overall
--       share (percentage points), and the verdict from the rule in the header.
-- Why:  one line per pair says whether the two fields carry information about each other.
WITH
-- What: the first-name reference list with the sex each name implies.
-- Why:  evidence for FLD-01/02: if the sex column means anything, men's names should sit under M.
name_sex (first_name, implied_sex) AS (
    VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
           ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
           ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
           ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
           ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
           ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
           ('Yaa', 'female'), ('Zuwera', 'female'),
           ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous')
),
-- What: every pair under test, stacked as (pair ID, group value, category value), one row per record.
-- Why:  lets one set of statistics below serve every pair, instead of repeating the maths per pair.
tested_pairs AS (
    -- What: FLD-01: sex after ISO 5218 mapping (group) against name-implied sex (male/female names only).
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
    -- What: FLD-02: each raw sex spelling (group) against name-implied sex.
    -- Why:  checks no single spelling (e.g. '1' or 'Male') carries the signal the mapped value lacks.
    SELECT 'FLD-02',
           'patients: raw sex spelling vs name-implied sex',
           coalesce(p.sex, '(blank)'),
           ns.implied_sex
    FROM patients p
    JOIN name_sex ns ON ns.first_name = initcap(lower(trim(p.first_name)))
    WHERE ns.implied_sex IN ('male', 'female')

    UNION ALL
    -- What: FLD-04: city (group) against region (category).
    -- Why:  if region followed city, each city's patients would sit almost entirely in one region.
    SELECT 'FLD-04',
           'patients: city vs region',
           p.city,
           p.region
    FROM patients p

    UNION ALL
    -- What: FLD-07: visit specialty Paediatrics or not (group) against patient under 18 or not (category).
    -- Why:  if specialty and birth date were both right, Paediatrics visits would be mostly children.
    SELECT 'FLD-07',
           'patients/encounters: Paediatrics visit vs patient under 18',
           CASE WHEN s.specialty_name = 'Paediatrics' THEN 'Paediatrics' ELSE 'other specialties' END,
           CASE WHEN (e.admission_date - p.date_of_birth) / 365.25 < 18 THEN 'under 18' ELSE '18 and over' END
    FROM encounters e
    JOIN patients p    ON p.patient_id   = e.patient_id
    JOIN specialties s ON s.specialty_id = e.specialty_id
),
-- What: the observed count in each crosstab cell.
-- Why:  the "O" in chi-square.
cells AS (
    SELECT check_id, group_value, category_value, count(*) AS observed
    FROM tested_pairs
    GROUP BY check_id, group_value, category_value
),
-- What: row totals (per group), column totals (per category) and the grand total, per pair.
-- Why:  needed for each cell's expected count and for the shares.
group_totals    AS (SELECT check_id, group_value,    sum(observed) AS group_n    FROM cells GROUP BY 1, 2),
category_totals AS (SELECT check_id, category_value, sum(observed) AS category_n FROM cells GROUP BY 1, 2),
pair_totals     AS (SELECT check_id, sum(observed) AS total_n FROM cells GROUP BY 1),
-- What: every group x category cell (including empty ones, counted as 0) with observed and expected
--       counts; expected = group total x category total / grand total.
-- Why:  chi-square must include empty cells, which a plain GROUP BY would leave out.
grid AS (
    SELECT g.check_id, g.group_value, c.category_value,
           g.group_n, c.category_n, t.total_n,
           coalesce(x.observed, 0)                           AS observed,
           g.group_n::numeric * c.category_n / t.total_n     AS expected
    FROM group_totals g
    JOIN category_totals c ON c.check_id = g.check_id
    JOIN pair_totals t     ON t.check_id = g.check_id
    LEFT JOIN cells x      ON x.check_id = g.check_id
                          AND x.group_value = g.group_value
                          AND x.category_value = c.category_value
),
-- What: per pair, chi-square (sum of (observed - expected)^2 / expected) and the largest gap between
--       a group's share of a category and that category's overall share, in percentage points.
-- Why:  the two numbers the "no signal" rule uses.
stats AS (
    SELECT check_id,
           max(total_n)                                                   AS rows_tested,
           count(DISTINCT group_value)                                    AS groups,
           count(DISTINCT category_value)                                 AS categories,
           sum((observed - expected) ^ 2 / expected)                      AS chi_square,
           max(abs(100.0 * observed / group_n - 100.0 * category_n / total_n)) AS max_deviation_pp
    FROM grid
    GROUP BY check_id
)
SELECT s.check_id,
       p.pair,
       s.rows_tested,
       s.groups,
       s.categories,
       round(s.chi_square, 1)                                                          AS chi_square,
       round(sqrt(s.chi_square / (s.rows_tested * (least(s.groups, s.categories) - 1))), 4) AS cramers_v,
       round(s.max_deviation_pp, 2)                                                    AS max_deviation_pp,
       CASE WHEN sqrt(s.chi_square / (s.rows_tested * (least(s.groups, s.categories) - 1))) < 0.05
             AND s.max_deviation_pp <= 3
            THEN 'no signal (unreliable)'
            ELSE 'signal' END                                                          AS verdict
FROM stats s
JOIN (SELECT DISTINCT check_id, pair FROM tested_pairs) p ON p.check_id = s.check_id
ORDER BY s.check_id;

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-01/02 crosstab: for each raw sex spelling and its ISO 5218 mapping, the patients with a
--       male name, a female name, and the share of male names.
-- Why:  shows the share of men's names is about the same under every sex code.
SELECT coalesce(p.sex, '(blank)') AS sex_raw,
       CASE WHEN p.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
            WHEN p.sex IN ('F', 'f', 'Female', '2') THEN 'F'
            ELSE 'Unknown' END                                     AS sex_iso5218,
       count(*) FILTER (WHERE ns.implied_sex = 'male')             AS male_names,
       count(*) FILTER (WHERE ns.implied_sex = 'female')           AS female_names,
       count(*) FILTER (WHERE ns.implied_sex = 'ambiguous')        AS ambiguous_names,
       round(100.0 * count(*) FILTER (WHERE ns.implied_sex = 'male')
             / count(*) FILTER (WHERE ns.implied_sex IN ('male', 'female')), 1) AS pct_male_names
FROM patients p
JOIN (VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
             ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
             ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
             ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
             ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
             ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
             ('Yaa', 'female'), ('Zuwera', 'female'),
             ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous'))
     AS ns (first_name, implied_sex)
  ON ns.first_name = initcap(lower(trim(p.first_name)))
GROUP BY 1, 2
ORDER BY 2, 1;

-- What: FLD-04 crosstab: for each city, the share of its patients in its own (correct) region and the
--       smallest and largest share in any one region.
-- Why:  if region followed city the "own region" share would be near 100%; about 10% means 1 in 10 regions.
WITH city_region (city, region) AS (
    VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
           ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'), ('Ho', 'Volta')
),
per_region AS (
    SELECT p.city, p.region, count(*) AS patients,
           100.0 * count(*) / sum(count(*)) OVER (PARTITION BY p.city) AS pct_of_city
    FROM patients p
    GROUP BY p.city, p.region
)
SELECT pr.city,
       sum(pr.patients)                                                     AS patients,
       cr.region                                                            AS correct_region,
       round(max(pr.pct_of_city) FILTER (WHERE pr.region = cr.region), 1)   AS pct_in_correct_region,
       round(min(pr.pct_of_city), 1)                                        AS lowest_pct_any_region,
       round(max(pr.pct_of_city), 1)                                        AS highest_pct_any_region,
       count(DISTINCT pr.region)                                            AS regions_seen
FROM per_region pr
JOIN city_region cr ON cr.city = pr.city
GROUP BY pr.city, cr.region
ORDER BY pr.city;

-- What: FLD-06/07 crosstab: visits by Paediatrics or not, and patient under 18 or not, with the
--       share of children.
-- Why:  if Paediatrics treated children, its share of under-18s would be far above the other specialties'.
SELECT CASE WHEN s.specialty_name = 'Paediatrics' THEN 'Paediatrics' ELSE 'other specialties' END AS specialty,
       count(*)                                                                      AS visits,
       count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 < 18)    AS under_18,
       count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 >= 18)   AS aged_18_and_over,
       round(100.0 * count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 < 18)
             / count(*), 1)                                                          AS pct_under_18
FROM encounters e
JOIN patients p    ON p.patient_id   = e.patient_id
JOIN specialties s ON s.specialty_id = e.specialty_id
GROUP BY 1
ORDER BY 1;
