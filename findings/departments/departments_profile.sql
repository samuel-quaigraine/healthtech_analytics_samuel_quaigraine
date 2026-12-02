-- =====================================================================================
-- File:    findings/departments/departments_profile.sql
-- Purpose: Describe every column of clinical.departments (nulls, distinct values, range,
--          most common value) and count departments per hospital.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/departments/departments_profile.sql
-- Output:  findings/output/departments_profile.txt (feeds findings/departments/README.md)
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "departments" instead of "clinical.departments".
SET search_path TO clinical, public;

-- What: one result row per column: data type, row count, blanks, distinct values, repeats,
--       smallest and largest value, and the most frequent value with how often it occurs.
-- Why:  the column table in README.md is built from this output, never typed from memory.
--       "repeated_rows" = filled-in rows that reuse a value already seen (filled rows minus distinct values);
--       "most_common" ties are broken by the smallest value.
--
-- What: profile of department_id, the department's identifier.
-- Why:  providers and encounters point to it, so it must never be blank or reused.
SELECT 'department_id'                                 AS column_name,
       pg_typeof(min(department_id))::text             AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(department_id)                 AS null_rows,
       count(DISTINCT department_id)                   AS distinct_values,
       count(department_id) - count(DISTINCT department_id) AS repeated_rows,
       min(department_id)::text                        AS min_value,
       max(department_id)::text                        AS max_value,
       (SELECT department_id || ' (' || count(*) || ')' FROM departments
         WHERE department_id IS NOT NULL GROUP BY department_id
         ORDER BY count(*) DESC, department_id LIMIT 1) AS most_common
FROM departments
UNION ALL
-- What: profile of department_name.
-- Why:  shows the same names repeat across hospitals (expected: one Cardiology per hospital).
SELECT 'department_name',
       pg_typeof(min(department_name))::text,
       count(*),
       count(*) - count(department_name),
       count(DISTINCT department_name),
       count(department_name) - count(DISTINCT department_name),
       min(department_name),
       max(department_name),
       (SELECT department_name || ' (' || count(*) || ')' FROM departments
         WHERE department_name IS NOT NULL GROUP BY department_name
         ORDER BY count(*) DESC, department_name LIMIT 1)
FROM departments
UNION ALL
-- What: profile of hospital_id.
-- Why:  shows how many hospitals there are and how many departments each has.
SELECT 'hospital_id',
       pg_typeof(min(hospital_id))::text,
       count(*),
       count(*) - count(hospital_id),
       count(DISTINCT hospital_id),
       count(hospital_id) - count(DISTINCT hospital_id),
       min(hospital_id)::text,
       max(hospital_id)::text,
       (SELECT hospital_id || ' (' || count(*) || ')' FROM departments
         WHERE hospital_id IS NOT NULL GROUP BY hospital_id
         ORDER BY count(*) DESC, hospital_id LIMIT 1)
FROM departments
UNION ALL
-- What: profile of hospital_name, which is repeated on every department row.
-- Why:  it should have exactly as many distinct values as hospital_id; DEP-03/04 test that properly.
SELECT 'hospital_name',
       pg_typeof(min(hospital_name))::text,
       count(*),
       count(*) - count(hospital_name),
       count(DISTINCT hospital_name),
       count(hospital_name) - count(DISTINCT hospital_name),
       min(hospital_name),
       max(hospital_name),
       (SELECT hospital_name || ' (' || count(*) || ')' FROM departments
         WHERE hospital_name IS NOT NULL GROUP BY hospital_name
         ORDER BY count(*) DESC, hospital_name LIMIT 1)
FROM departments;

-- What: counts departments per hospital, showing hospital ID and name side by side.
-- Why:  the value breakdown for the two low-cardinality columns (3 hospitals); it shows Tema General
--       has 9 departments, not 12 (see DEP-07).
SELECT hospital_id, hospital_name, count(*) AS departments
FROM departments
GROUP BY hospital_id, hospital_name
ORDER BY hospital_id;
