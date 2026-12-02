-- =====================================================================================
-- File:    findings/specialties/specialties_profile.sql
-- Purpose: Describe every column of clinical.specialties (nulls, distinct values, range,
--          most common value) and list the whole table.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/specialties/specialties_profile.sql
-- Output:  findings/output/specialties_profile.txt (feeds findings/specialties/README.md)
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "specialties" instead of "clinical.specialties".
SET search_path TO clinical, public;

-- What: one result row per column: data type, row count, blanks, distinct values, repeats,
--       smallest and largest value, and the most frequent value with how often it occurs.
-- Why:  the column table in README.md is built from this output, never typed from memory.
--       "repeated_rows" = filled-in rows that reuse a value already seen (filled rows minus distinct values);
--       "most_common" ties are broken by the smallest value.
--
-- What: profile of specialty_id, the specialty's identifier.
-- Why:  confirms the ID is never blank and never reused, so other tables can safely point to it.
SELECT 'specialty_id'                                  AS column_name,
       pg_typeof(min(specialty_id))::text              AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(specialty_id)                  AS null_rows,
       count(DISTINCT specialty_id)                    AS distinct_values,
       count(specialty_id) - count(DISTINCT specialty_id) AS repeated_rows,
       min(specialty_id)::text                         AS min_value,
       max(specialty_id)::text                         AS max_value,
       (SELECT specialty_id || ' (' || count(*) || ')' FROM specialties
         WHERE specialty_id IS NOT NULL GROUP BY specialty_id
         ORDER BY count(*) DESC, specialty_id LIMIT 1) AS most_common
FROM specialties
UNION ALL
-- What: profile of specialty_name, the specialty's display name.
-- Why:  a blank or repeated name would split or hide a specialty in Q1, Q3 and Q4.
SELECT 'specialty_name',
       pg_typeof(min(specialty_name))::text,
       count(*),
       count(*) - count(specialty_name),
       count(DISTINCT specialty_name),
       count(specialty_name) - count(DISTINCT specialty_name),
       min(specialty_name),
       max(specialty_name),
       (SELECT specialty_name || ' (' || count(*) || ')' FROM specialties
         WHERE specialty_name IS NOT NULL GROUP BY specialty_name
         ORDER BY count(*) DESC, specialty_name LIMIT 1)
FROM specialties;

-- What: lists all 12 specialties with their IDs.
-- Why:  no column has 10 or fewer distinct values to break down, and the table is small enough
--       to show whole, which is clearer than a value count.
SELECT specialty_id, specialty_name
FROM specialties
ORDER BY specialty_id;
