-- =====================================================================================
-- File:    findings/diagnoses/diagnoses_profile.sql
-- Purpose: Describe every column of clinical.diagnoses (nulls, distinct values, range,
--          most common value) and break down codes, primary flag and diagnoses per visit.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/diagnoses/diagnoses_profile.sql
-- Output:  findings/output/diagnoses_profile.txt (feeds findings/diagnoses/README.md)
-- Rules:   "Clean code" = the ICD-10 code with its dot restored: a dot after the 3rd character
--          when the code is longer than 3 characters and has no dot (I639 -> I63.9).
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "diagnoses" instead of "clinical.diagnoses".
SET search_path TO clinical, public;

-- What: one result row per column: data type, row count, blanks, distinct values, repeats,
--       smallest and largest value, and the most frequent value with how often it occurs.
-- Why:  the column table in README.md is built from this output, never typed from memory.
--       "repeated_rows" = filled-in rows that reuse a value already seen (filled rows minus distinct values);
--       "most_common" ties are broken by the smallest value.
--
-- What: profile of diagnosis_id, the diagnosis row's identifier.
-- Why:  confirms every row has its own ID; duplicates (DIA-04) differ only in this column.
SELECT 'diagnosis_id'                                  AS column_name,
       pg_typeof(min(diagnosis_id))::text              AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(diagnosis_id)                  AS null_rows,
       count(DISTINCT diagnosis_id)                    AS distinct_values,
       count(diagnosis_id) - count(DISTINCT diagnosis_id) AS repeated_rows,
       min(diagnosis_id)::text                         AS min_value,
       max(diagnosis_id)::text                         AS max_value,
       (SELECT diagnosis_id || ' (' || count(*) || ')' FROM diagnoses
         WHERE diagnosis_id IS NOT NULL GROUP BY diagnosis_id
         ORDER BY count(*) DESC, diagnosis_id LIMIT 1) AS most_common
FROM diagnoses
UNION ALL
-- What: profile of encounter_id, the visit the diagnosis belongs to.
-- Why:  Q2 pairs diagnoses with procedures through the visit; distinct values = visits with a diagnosis.
SELECT 'encounter_id',
       pg_typeof(min(encounter_id))::text,
       count(*),
       count(*) - count(encounter_id),
       count(DISTINCT encounter_id),
       count(encounter_id) - count(DISTINCT encounter_id),
       min(encounter_id)::text,
       max(encounter_id)::text,
       (SELECT encounter_id || ' (' || count(*) || ')' FROM diagnoses
         WHERE encounter_id IS NOT NULL GROUP BY encounter_id
         ORDER BY count(*) DESC, encounter_id LIMIT 1)
FROM diagnoses
UNION ALL
-- What: profile of icd10_code as stored.
-- Why:  the condition in Q2; distinct values here are spellings, not conditions (see the clean-code count).
SELECT 'icd10_code',
       pg_typeof(min(icd10_code))::text,
       count(*),
       count(*) - count(icd10_code),
       count(DISTINCT icd10_code),
       count(icd10_code) - count(DISTINCT icd10_code),
       min(icd10_code),
       max(icd10_code),
       (SELECT icd10_code || ' (' || count(*) || ')' FROM diagnoses
         WHERE icd10_code IS NOT NULL GROUP BY icd10_code
         ORDER BY count(*) DESC, icd10_code LIMIT 1)
FROM diagnoses
UNION ALL
-- What: profile of icd10_description, the condition's name.
-- Why:  if it has 20 values while the code has 37, the description is the cleaner of the two (DIA-03).
SELECT 'icd10_description',
       pg_typeof(min(icd10_description))::text,
       count(*),
       count(*) - count(icd10_description),
       count(DISTINCT icd10_description),
       count(icd10_description) - count(DISTINCT icd10_description),
       min(icd10_description),
       max(icd10_description),
       (SELECT icd10_description || ' (' || count(*) || ')' FROM diagnoses
         WHERE icd10_description IS NOT NULL GROUP BY icd10_description
         ORDER BY count(*) DESC, icd10_description LIMIT 1)
FROM diagnoses
UNION ALL
-- What: profile of is_primary (true = the main reason for the visit). min/max shown as text: false < true.
-- Why:  each visit should have exactly one primary diagnosis (DIA-06 to DIA-08).
SELECT 'is_primary',
       pg_typeof(bool_and(is_primary))::text,
       count(*),
       count(*) - count(is_primary),
       count(DISTINCT is_primary),
       count(is_primary) - count(DISTINCT is_primary),
       min(is_primary::text),
       max(is_primary::text),
       (SELECT is_primary || ' (' || count(*) || ')' FROM diagnoses
         WHERE is_primary IS NOT NULL GROUP BY is_primary
         ORDER BY count(*) DESC, is_primary LIMIT 1)
FROM diagnoses
UNION ALL
-- What: profile of diagnosed_at, the date of the diagnosis.
-- Why:  should fall inside the visit's dates (DIA-10).
SELECT 'diagnosed_at',
       pg_typeof(min(diagnosed_at))::text,
       count(*),
       count(*) - count(diagnosed_at),
       count(DISTINCT diagnosed_at),
       count(diagnosed_at) - count(DISTINCT diagnosed_at),
       min(diagnosed_at)::text,
       max(diagnosed_at)::text,
       (SELECT diagnosed_at || ' (' || count(*) || ')' FROM diagnoses
         WHERE diagnosed_at IS NOT NULL GROUP BY diagnosed_at
         ORDER BY count(*) DESC, diagnosed_at LIMIT 1)
FROM diagnoses;

-- What: counts rows by the primary flag, with its share of all rows.
-- Why:  value breakdown for the only column with 10 or fewer distinct values.
SELECT is_primary, count(*) AS diagnoses, round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct
FROM diagnoses
GROUP BY is_primary
ORDER BY is_primary;

-- What: rows per clean code, split into stored with the dot and stored without it, with the description.
-- Why:  shows the 37 stored spellings collapse to 20 conditions, and how many rows lost their dot.
SELECT CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
            THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
            ELSE icd10_code END                                   AS clean_code,
       min(icd10_description)                                     AS description,
       count(*)                                                   AS diagnoses,
       count(*) FILTER (WHERE icd10_code ~ '\.' OR length(icd10_code) <= 3) AS stored_correctly,
       count(*) FILTER (WHERE icd10_code !~ '\.' AND length(icd10_code) > 3) AS stored_without_dot
FROM diagnoses
GROUP BY 1
ORDER BY 1;

-- What: how many visits have 1, 2, 3... diagnosis rows.
-- Why:  shows the typical visit carries 1 or 2 diagnoses; Q2's pairs multiply with this number.
SELECT diagnoses_on_visit, count(*) AS visits
FROM (SELECT encounter_id, count(*) AS diagnoses_on_visit FROM diagnoses GROUP BY encounter_id) x
GROUP BY 1
ORDER BY 1;
