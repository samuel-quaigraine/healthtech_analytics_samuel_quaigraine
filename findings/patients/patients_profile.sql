-- =====================================================================================
-- File:    findings/patients/patients_profile.sql
-- Purpose: Describe every column of clinical.patients (nulls, distinct values, range,
--          most common value) and break down sex, city and region.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/patients/patients_profile.sql
-- Output:  findings/output/patients_profile.txt (feeds findings/patients/README.md)
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "patients" instead of "clinical.patients".
SET search_path TO clinical, public;

-- What: loads the named dates and ID-block boundaries (upgrade date, ID blocks, scale-up steps).
-- Why:  each value is defined and explained once, in findings/_data_bounds.sql.
\ir ../_data_bounds.sql

-- What: one result row per column: data type, row count, blanks, distinct values, repeats,
--       smallest and largest value, and the most frequent value with how often it occurs.
-- Why:  the column table in README.md is built from this output, never typed from memory.
--       "repeated_rows" = filled-in rows that reuse a value already seen (filled rows minus distinct values);
--       "most_common" ties are broken by the smallest value.
--
-- What: profile of patient_id, the patient's identifier.
-- Why:  encounters point to it; distinct patients in Q1 are counted on it.
SELECT 'patient_id'                                    AS column_name,
       pg_typeof(min(patient_id))::text                AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(patient_id)                    AS null_rows,
       count(DISTINCT patient_id)                      AS distinct_values,
       count(patient_id) - count(DISTINCT patient_id)  AS repeated_rows,
       min(patient_id)::text                           AS min_value,
       max(patient_id)::text                           AS max_value,
       (SELECT patient_id || ' (' || count(*) || ')' FROM patients
         WHERE patient_id IS NOT NULL GROUP BY patient_id
         ORDER BY count(*) DESC, patient_id LIMIT 1)   AS most_common
FROM patients
UNION ALL
-- What: profile of first_name.
-- Why:  names are used to spot duplicate patients (PAT-01, PAT-02) and badly typed names (PAT-03).
--       Min and max are name lengths and "most common" is a count only, so no patient name is printed.
SELECT 'first_name',
       pg_typeof(min(first_name))::text,
       count(*),
       count(*) - count(first_name),
       count(DISTINCT first_name),
       count(first_name) - count(DISTINCT first_name),
       min(length(first_name)) || ' characters',
       max(length(first_name)) || ' characters',
       (SELECT 'one name used ' || count(*) || ' times' FROM patients
         WHERE first_name IS NOT NULL GROUP BY first_name
         ORDER BY count(*) DESC, first_name LIMIT 1)
FROM patients
UNION ALL
-- What: profile of last_name.
-- Why:  same purpose as first_name.
SELECT 'last_name',
       pg_typeof(min(last_name))::text,
       count(*),
       count(*) - count(last_name),
       count(DISTINCT last_name),
       count(last_name) - count(DISTINCT last_name),
       min(length(last_name)) || ' characters',
       max(length(last_name)) || ' characters',
       (SELECT 'one name used ' || count(*) || ' times' FROM patients
         WHERE last_name IS NOT NULL GROUP BY last_name
         ORDER BY count(*) DESC, last_name LIMIT 1)
FROM patients
UNION ALL
-- What: profile of date_of_birth.
-- Why:  age drives clinical plausibility checks; min/max expose impossible dates (PAT-07, PAT-08).
--       Only years and counts are printed: no date of birth leaves the database.
SELECT 'date_of_birth',
       pg_typeof(min(date_of_birth))::text,
       count(*),
       count(*) - count(date_of_birth),
       count(DISTINCT date_of_birth),
       count(date_of_birth) - count(DISTINCT date_of_birth),
       extract(year FROM min(date_of_birth))::text || ' (year)',
       extract(year FROM max(date_of_birth))::text || ' (year)',
       (SELECT 'one date shared by ' || count(*) || ' patients' FROM patients
         WHERE date_of_birth IS NOT NULL GROUP BY date_of_birth
         ORDER BY count(*) DESC, date_of_birth LIMIT 1)
FROM patients
UNION ALL
-- What: profile of sex, stored as free text.
-- Why:  shows how many spellings exist before the ISO 5218 mapping (PAT-04 to PAT-06).
SELECT 'sex',
       pg_typeof(min(sex))::text,
       count(*),
       count(*) - count(sex),
       count(DISTINCT sex),
       count(sex) - count(DISTINCT sex),
       min(sex),
       max(sex),
       (SELECT sex || ' (' || count(*) || ')' FROM patients
         WHERE sex IS NOT NULL GROUP BY sex
         ORDER BY count(*) DESC, sex LIMIT 1)
FROM patients
UNION ALL
-- What: profile of city.
-- Why:  city and region should agree; PAT-10 tests that.
SELECT 'city',
       pg_typeof(min(city))::text,
       count(*),
       count(*) - count(city),
       count(DISTINCT city),
       count(city) - count(DISTINCT city),
       min(city),
       max(city),
       (SELECT city || ' (' || count(*) || ')' FROM patients
         WHERE city IS NOT NULL GROUP BY city
         ORDER BY count(*) DESC, city LIMIT 1)
FROM patients
UNION ALL
-- What: profile of region.
-- Why:  same purpose as city.
SELECT 'region',
       pg_typeof(min(region))::text,
       count(*),
       count(*) - count(region),
       count(DISTINCT region),
       count(region) - count(DISTINCT region),
       min(region),
       max(region),
       (SELECT region || ' (' || count(*) || ')' FROM patients
         WHERE region IS NOT NULL GROUP BY region
         ORDER BY count(*) DESC, region LIMIT 1)
FROM patients
UNION ALL
-- What: profile of registered_at, the date the patient was registered.
-- Why:  a birth after registration is impossible (PAT-09).
SELECT 'registered_at',
       pg_typeof(min(registered_at))::text,
       count(*),
       count(*) - count(registered_at),
       count(DISTINCT registered_at),
       count(registered_at) - count(DISTINCT registered_at),
       min(registered_at)::text,
       max(registered_at)::text,
       (SELECT registered_at || ' (' || count(*) || ')' FROM patients
         WHERE registered_at IS NOT NULL GROUP BY registered_at
         ORDER BY count(*) DESC, registered_at LIMIT 1)
FROM patients;

-- What: counts patients by each raw sex value, blanks included.
-- Why:  value breakdown: shows the nine spellings plus blank that the mapping must handle.
SELECT coalesce(sex, '(blank)') AS sex, count(*) AS patients
FROM patients
GROUP BY sex
ORDER BY count(*) DESC;

-- What: counts patients by sex after the ISO 5218 mapping (1/M/m/Male = M; 2/F/f/Female = F;
--       U and blank = Unknown).
-- Why:  shows what the cleaned column would look like; the reporting layer will use this mapping.
SELECT CASE WHEN sex IN ('M', 'm', 'Male', '1')   THEN 'M'
            WHEN sex IN ('F', 'f', 'Female', '2') THEN 'F'
            ELSE 'Unknown' END AS sex_iso5218,
       count(*) AS patients
FROM patients
GROUP BY 1
ORDER BY 1;

-- What: counts patients by city.
-- Why:  value breakdown for a low-cardinality column (7 cities).
SELECT city, count(*) AS patients
FROM patients
GROUP BY city
ORDER BY city;

-- What: counts patients by region.
-- Why:  value breakdown for a low-cardinality column (10 regions).
SELECT region, count(*) AS patients
FROM patients
GROUP BY region
ORDER BY region;

-- What: counts patients in the main ID range and in the 740001+ block.
-- Why:  the 740001+ block looks like a second import (capitals, extra spaces, duplicates); PAT-14.
SELECT CASE WHEN patient_id >= :patient_block_start THEN :'patient_block_start' || ' and above'
            ELSE 'below ' || :'patient_block_start' END AS id_block,
       count(*) AS patients,
       min(patient_id) AS first_id,
       max(patient_id) AS last_id
FROM patients
GROUP BY 1
ORDER BY 1 DESC;
