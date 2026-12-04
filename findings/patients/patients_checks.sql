-- =====================================================================================
-- File:    findings/patients/patients_checks.sql
-- Purpose: Data quality checks PAT-01 to PAT-14 on clinical.patients.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/patients/patients_checks.sql
-- Output:  findings/output/patients_checks.txt (feeds patients_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- Rules:   sex is mapped with ISO 5218 (1/M/m/Male = M; 2/F/f/Female = F; U and blank = Unknown).
--          "End of the data" = the last admission date in encounters (derived; 2026-08-31 in this extract).
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: loads the named dates and ID-block boundaries (upgrade date, ID blocks, scale-up steps).
-- Why:  each value is defined and explained once, in findings/_data_bounds.sql.
\ir ../_data_bounds.sql

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table, one row per check, copied into patients_findings.md.
WITH
-- What: each patient with a cleaned name (trimmed, lower case) and sex mapped with ISO 5218.
-- Why:  duplicates hide behind capitals, spaces and different sex spellings; compare cleaned values.
normalised AS (
    SELECT p.*,
           lower(trim(first_name)) AS first_clean,
           lower(trim(last_name))  AS last_clean,
           CASE WHEN sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                WHEN sex IN ('F', 'f', 'Female', '2') THEN 'F'
                ELSE 'Unknown' END AS sex_clean
    FROM patients p
),
-- What: for each patient, how many patients share ALL their cleaned details, their position within
--       that group (by ID), and how many share just name and date of birth (window counts).
-- Why:  separates exact duplicates (PAT-01) from people who only share name and birthday (PAT-02).
grouped AS (
    SELECT n.*,
           count(*) OVER (PARTITION BY first_clean, last_clean, date_of_birth, sex_clean,
                                       city, region, registered_at)                 AS same_all,
           row_number() OVER (PARTITION BY first_clean, last_clean, date_of_birth, sex_clean,
                                           city, region, registered_at
                              ORDER BY patient_id)                                  AS copy_number,
           count(*) OVER (PARTITION BY first_clean, last_clean, date_of_birth)      AS same_name_dob
    FROM normalised n
),
-- What: the city-to-region map: each of the 7 cities sits in exactly one region.
-- Why:  the reference for PAT-10 (Accra/Tema = Greater Accra, Kumasi = Ashanti, Tamale = Northern,
--       Takoradi = Western, Cape Coast = Central, Ho = Volta).
city_region (city, region) AS (
    VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
           ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'), ('Ho', 'Volta')
),
-- What: the last admission date in the extract.
-- Why:  a birth date after the end of the data is impossible; measured against the data, not today.
data_end AS (
    SELECT max(admission_date) AS last_day FROM encounters
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts extra copies of a patient: same cleaned name, birth date, sex, city, region
    --       and registration date as a patient with a lower ID.
    -- Why:  one person under two IDs inflates distinct patients (Q1) and hides readmissions (Q3).
    SELECT 'PAT-01' AS check_id,
           'Duplicate patient: same name, DOB, sex (ISO 5218), city, region, registered_at; extra rows'
               AS check_description,
           count(*) AS rows_found
    FROM grouped
    WHERE copy_number > 1

    UNION ALL
    -- What: counts patients who share name and birth date with someone but differ in another detail.
    -- Why:  could be the same person with a changed detail, or two people; can't tell, so don't merge.
    SELECT 'PAT-02',
           'Same name and DOB as another patient, other details differ (rows)',
           count(*)
    FROM grouped
    WHERE same_name_dob > 1 AND same_all = 1

    UNION ALL
    -- What: counts patients whose first or last name isn't in normal form (first letter capital, rest
    --       lower case, no leading/trailing spaces).
    -- Why:  a sign of a second import; badly typed names defeat exact-match de-duplication.
    SELECT 'PAT-03',
           'Name with wrong capitals or extra spaces',
           count(*)
    FROM patients
    WHERE first_name <> initcap(trim(first_name)) OR last_name <> initcap(trim(last_name))

    UNION ALL
    -- What: counts filled-in sex values that are not exactly 'M' or 'F'.
    -- Why:  measures how many rows need the ISO 5218 mapping before sex can be used at all.
    SELECT 'PAT-04',
           'sex filled in but not exactly ''M'' or ''F''',
           count(*)
    FROM patients
    WHERE sex IS NOT NULL AND sex NOT IN ('M', 'F')

    UNION ALL
    -- What: counts patients with no sex recorded (blank in the CSV, loaded as NULL).
    -- Why:  missing sex can't be mapped; it becomes "Unknown".
    SELECT 'PAT-05',
           'sex blank (NULL after load)',
           count(*)
    FROM patients
    WHERE sex IS NULL

    UNION ALL
    -- What: counts patients whose sex is Unknown after the mapping (U or blank).
    -- Why:  the size of the Unknown group any sex-based analysis would have to carry.
    SELECT 'PAT-06',
           'sex Unknown after ISO 5218 mapping (U or blank)',
           count(*)
    FROM normalised
    WHERE sex_clean = 'Unknown'

    UNION ALL
    -- What: counts birth dates after the last day of the data.
    -- Why:  impossible: a patient can't be born after their recorded visits.
    SELECT 'PAT-07',
           'Date of birth after the end of the data (' || min(d.last_day) || ')',
           count(*)
    FROM patients p, data_end d
    WHERE p.date_of_birth > d.last_day

    UNION ALL
    -- What: counts birth dates before 1 January 1900.
    -- Why:  would make the patient over 126 years old at the end of the data; almost certainly a typing error.
    SELECT 'PAT-08',
           'Date of birth before ' || :'earliest_plausible_birth',
           count(*)
    FROM patients
    WHERE date_of_birth < :'earliest_plausible_birth'::date

    UNION ALL
    -- What: counts patients born after the date they were registered.
    -- Why:  impossible: either the birth date or the registration date is wrong.
    SELECT 'PAT-09',
           'Date of birth after registered_at',
           count(*)
    FROM patients
    WHERE date_of_birth > registered_at

    UNION ALL
    -- What: counts patients whose region is not the region their city is in.
    -- Why:  if most disagree, region (or city) can't be trusted for any geographic report.
    SELECT 'PAT-10',
           'City not in its stated region',
           count(*)
    FROM patients p
    JOIN city_region cr ON cr.city = p.city
    WHERE p.region <> cr.region

    UNION ALL
    -- What: counts patients with no encounters (anti-join: rows with no match in the other table).
    -- Why:  registered but never seen; normal in a two-year window, but worth counting.
    SELECT 'PAT-11',
           'Patient with no encounters',
           count(*)
    FROM patients p
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.patient_id = p.patient_id)

    UNION ALL
    -- What: counts patients with no registration date, or registered after the end of the data.
    -- Why:  a missing or future registration can't be right for a patient already in the system.
    SELECT 'PAT-12',
           'registered_at missing or after the end of the data',
           count(*)
    FROM patients p, data_end d
    WHERE p.registered_at IS NULL OR p.registered_at > d.last_day

    UNION ALL
    -- What: counts patients missing a first name, last name, birth date, city or region.
    -- Why:  core details that are blank would leave a patient unidentifiable or ungrouped.
    SELECT 'PAT-13',
           'First name, last name, DOB, city or region missing or blank',
           count(*)
    FROM patients
    WHERE coalesce(trim(first_name), '') = '' OR coalesce(trim(last_name), '') = ''
       OR date_of_birth IS NULL OR coalesce(trim(city), '') = '' OR coalesce(trim(region), '') = ''

    UNION ALL
    -- What: counts patients in the separate ID block from 740001 upwards.
    -- Why:  this block holds every duplicate and every badly typed name: a second import (see detail).
    SELECT 'PAT-14',
           'Patient in the ' || :patient_block_start || '+ ID block (second import)',
           count(*)
    FROM patients
    WHERE patient_id >= :patient_block_start
) AS summary
ORDER BY check_id;

-- What: where the problems sit: duplicates (PAT-01), name-and-DOB matches (PAT-02) and badly typed
--       names (PAT-03), split by ID block.
-- Why:  shows whether the problems are confined to the 740001+ block (PAT-14).
WITH normalised AS (
    SELECT p.*,
           lower(trim(first_name)) AS first_clean,
           lower(trim(last_name))  AS last_clean,
           CASE WHEN sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                WHEN sex IN ('F', 'f', 'Female', '2') THEN 'F'
                ELSE 'Unknown' END AS sex_clean
    FROM patients p
),
-- What: per patient, how many patients share every cleaned detail, its copy number, and how many
--       share name and date of birth only.
-- Why:  separates exact copies (PAT-01) from people who only share name and birthday (PAT-02).
grouped AS (
    SELECT n.*,
           count(*) OVER (PARTITION BY first_clean, last_clean, date_of_birth, sex_clean,
                                       city, region, registered_at)            AS same_all,
           row_number() OVER (PARTITION BY first_clean, last_clean, date_of_birth, sex_clean,
                                           city, region, registered_at
                              ORDER BY patient_id)                             AS copy_number,
           count(*) OVER (PARTITION BY first_clean, last_clean, date_of_birth) AS same_name_dob
    FROM normalised n
)
SELECT CASE WHEN patient_id >= :patient_block_start THEN :'patient_block_start' || ' and above'
            ELSE 'below ' || :'patient_block_start' END AS id_block,
       count(*)                                                    AS patients,
       count(*) FILTER (WHERE copy_number > 1)                     AS pat01_duplicate_copies,
       count(*) FILTER (WHERE same_name_dob > 1 AND same_all = 1)  AS pat02_name_dob_rows,
       count(*) FILTER (WHERE first_name <> initcap(trim(first_name))
                           OR last_name  <> initcap(trim(last_name))) AS pat03_badly_typed
FROM grouped
GROUP BY 1
ORDER BY 1 DESC;

-- What: counts the groups behind PAT-02 (patients sharing cleaned name and birth date but not all
--       details) and the largest group.
-- Why:  the first count is the number of groups; PAT-02 counts the rows in them.
SELECT count(DISTINCT (lower(trim(first_name)), lower(trim(last_name)), date_of_birth)) AS pat02_groups,
       count(*) AS pat02_rows,
       max(n) AS largest_group
FROM (
    SELECT p.*,
           count(*) OVER (PARTITION BY lower(trim(first_name)), lower(trim(last_name)), date_of_birth) AS n,
           count(*) OVER (PARTITION BY lower(trim(first_name)), lower(trim(last_name)), date_of_birth,
                                       CASE WHEN sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                                            WHEN sex IN ('F', 'f', 'Female', '2') THEN 'F'
                                            ELSE 'Unknown' END,
                                       city, region, registered_at) AS n_all
    FROM patients p
) x
WHERE n > 1 AND n_all = 1;

-- What: example duplicates: each copy in the 740001+ block next to the original it repeats,
--       with flags for what changed. IDs and flags only: names, birth dates and cities stay out of the output.
-- Why:  makes PAT-01 visible: same person, new ID, capitals and spaces changed, sex spelled differently.
SELECT o.patient_id                    AS original_id,
       c.patient_id                    AS copy_id,
       o.first_name <> c.first_name    AS first_name_spelled_differently,
       o.last_name  <> c.last_name     AS last_name_spelled_differently,
       o.sex IS DISTINCT FROM c.sex    AS sex_spelled_differently
FROM patients c
JOIN patients o
  ON o.patient_id < :patient_block_start
 AND lower(trim(o.first_name)) = lower(trim(c.first_name))
 AND lower(trim(o.last_name))  = lower(trim(c.last_name))
 AND o.date_of_birth = c.date_of_birth
 AND o.city = c.city
 AND o.registered_at = c.registered_at
WHERE c.patient_id >= :patient_block_start
ORDER BY c.patient_id
LIMIT 8;

-- What: how many encounters are recorded under the duplicate copies versus their originals.
-- Why:  if copies carry visits, one person's history is split across two IDs, which breaks
--       readmission detection (Q3) and inflates distinct patients (Q1).
WITH pairs AS (
    SELECT DISTINCT ON (c.patient_id) c.patient_id AS copy_id, o.patient_id AS original_id
    FROM patients c
    JOIN patients o
      ON o.patient_id < c.patient_id
     AND lower(trim(o.first_name)) = lower(trim(c.first_name))
     AND lower(trim(o.last_name))  = lower(trim(c.last_name))
     AND o.date_of_birth = c.date_of_birth
     AND o.city = c.city
     AND o.region = c.region
     AND o.registered_at = c.registered_at
    ORDER BY c.patient_id, o.patient_id
)
SELECT count(*)                                                              AS duplicate_pairs,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM encounters e
                                      WHERE e.patient_id = pairs.copy_id))   AS copies_with_encounters,
       (SELECT count(*) FROM encounters e JOIN pairs p2 ON e.patient_id = p2.copy_id)     AS encounters_on_copies,
       (SELECT count(*) FROM encounters e JOIN pairs p2 ON e.patient_id = p2.original_id) AS encounters_on_originals
FROM pairs;

-- What: birth-date problems by type, with the year of the most extreme value, plus patients with any of the three.
-- Why:  explains PAT-07 to PAT-09; the last row is the number of distinct patients the three checks cover together
--       (they overlap), which is how many birth dates the reporting layer blanks (R-06). Years only: no date of
--       birth leaves the database.
WITH bounds AS (
    -- What: the last admission date in the extract, and the earliest plausible birth date.
    -- Why:  PAT-07 and PAT-08 use them; an earlier date would make a patient over 126 years old at the extract's end.
    SELECT max(admission_date) AS last_day, :'earliest_plausible_birth'::date AS earliest_plausible_birth
    FROM encounters
),
flags AS (
    -- What: one row per patient with the three birth-date problems as true/false.
    -- Why:  lets the overlap be counted once instead of added up.
    SELECT p.date_of_birth, p.registered_at,
           p.date_of_birth > b.last_day                 AS after_data,
           p.date_of_birth < b.earliest_plausible_birth AS before_1900,
           p.date_of_birth > p.registered_at            AS after_registration
    FROM patients p CROSS JOIN bounds b
)
-- What: PAT-07 patients and the latest birth year among them.
-- Why:  shows how far past the end of the data the birth dates go.
SELECT 'born after end of data' AS problem, count(*) AS patients,
       extract(year FROM max(date_of_birth))::text || ' (latest year)' AS extreme
FROM flags WHERE after_data
UNION ALL
-- What: PAT-08 patients and the earliest birth year among them.
-- Why:  shows how implausible the oldest birth dates are.
SELECT 'born before 1900', count(*), extract(year FROM min(date_of_birth))::text || ' (earliest year)'
FROM flags WHERE before_1900
UNION ALL
-- What: PAT-09 patients and the largest gap between registration and birth.
-- Why:  shows how far birth dates fall after registration.
SELECT 'born after registration', count(*), max(date_of_birth - registered_at) || ' days (largest gap)'
FROM flags WHERE after_registration
UNION ALL
-- What: distinct patients with any of the three problems.
-- Why:  the three overlap; this is the number of birth dates the reporting layer blanks (R-06).
SELECT 'any of the three (distinct patients)', count(*), NULL::text
FROM flags WHERE after_data OR before_1900 OR after_registration;

-- What: crosstab of city against region: how many patients of each city sit in each region.
-- Why:  explains PAT-10: if city and region were consistent, each city would appear in one region only.
SELECT city,
       count(*) FILTER (WHERE region = 'Greater Accra') AS greater_accra,
       count(*) FILTER (WHERE region = 'Ashanti')       AS ashanti,
       count(*) FILTER (WHERE region = 'Northern')      AS northern,
       count(*) FILTER (WHERE region = 'Western')       AS western,
       count(*) FILTER (WHERE region = 'Central')       AS central,
       count(*) FILTER (WHERE region = 'Volta')         AS volta,
       count(*) FILTER (WHERE region = 'Eastern')       AS eastern,
       count(*) FILTER (WHERE region = 'Bono')          AS bono,
       count(*) FILTER (WHERE region = 'Upper East')    AS upper_east,
       count(*) FILTER (WHERE region = 'Upper West')    AS upper_west
FROM patients
GROUP BY city
ORDER BY city;
