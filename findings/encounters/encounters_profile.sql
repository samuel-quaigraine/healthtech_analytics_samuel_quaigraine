-- =====================================================================================
-- File:    findings/encounters/encounters_profile.sql
-- Purpose: Describe every column of clinical.encounters (nulls, distinct values, range,
--          most common value) and break down visit type, admission source, discharge
--          disposition, length of stay, department coverage and monthly volume.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/encounters/encounters_profile.sql
-- Output:  findings/output/encounters_profile.txt (feeds findings/encounters/README.md)
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "encounters" instead of "clinical.encounters".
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
-- What: profile of encounter_id, the visit's identifier.
-- Why:  diagnoses, procedures and billing point to it; it is the grain of Q1, Q3 and Q4.
SELECT 'encounter_id'                                  AS column_name,
       pg_typeof(min(encounter_id))::text              AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(encounter_id)                  AS null_rows,
       count(DISTINCT encounter_id)                    AS distinct_values,
       count(encounter_id) - count(DISTINCT encounter_id) AS repeated_rows,
       min(encounter_id)::text                         AS min_value,
       max(encounter_id)::text                         AS max_value,
       (SELECT encounter_id || ' (' || count(*) || ')' FROM encounters
         WHERE encounter_id IS NOT NULL GROUP BY encounter_id
         ORDER BY count(*) DESC, encounter_id LIMIT 1) AS most_common
FROM encounters
UNION ALL
-- What: profile of patient_id.
-- Why:  distinct patients (Q1) and readmissions (Q3) are counted on it.
SELECT 'patient_id',
       pg_typeof(min(patient_id))::text,
       count(*),
       count(*) - count(patient_id),
       count(DISTINCT patient_id),
       count(patient_id) - count(DISTINCT patient_id),
       min(patient_id)::text,
       max(patient_id)::text,
       (SELECT patient_id || ' (' || count(*) || ')' FROM encounters
         WHERE patient_id IS NOT NULL GROUP BY patient_id
         ORDER BY count(*) DESC, patient_id LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of provider_id.
-- Why:  links the visit to a provider, and through them to a specialty and department.
SELECT 'provider_id',
       pg_typeof(min(provider_id))::text,
       count(*),
       count(*) - count(provider_id),
       count(DISTINCT provider_id),
       count(provider_id) - count(DISTINCT provider_id),
       min(provider_id)::text,
       max(provider_id)::text,
       (SELECT provider_id || ' (' || count(*) || ')' FROM encounters
         WHERE provider_id IS NOT NULL GROUP BY provider_id
         ORDER BY count(*) DESC, provider_id LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of department_id (recorded only since a system upgrade).
-- Why:  the only source of past provider departments; its blanks limit what history can be recovered.
SELECT 'department_id',
       pg_typeof(min(department_id))::text,
       count(*),
       count(*) - count(department_id),
       count(DISTINCT department_id),
       count(department_id) - count(DISTINCT department_id),
       min(department_id)::text,
       max(department_id)::text,
       (SELECT department_id || ' (' || count(*) || ')' FROM encounters
         WHERE department_id IS NOT NULL GROUP BY department_id
         ORDER BY count(*) DESC, department_id LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of visit_type (outpatient, inpatient, emergency).
-- Why:  Q1 breaks workload down by it; Q3's index visits may be limited to inpatient stays.
SELECT 'visit_type',
       pg_typeof(min(visit_type))::text,
       count(*),
       count(*) - count(visit_type),
       count(DISTINCT visit_type),
       count(visit_type) - count(DISTINCT visit_type),
       min(visit_type),
       max(visit_type),
       (SELECT visit_type || ' (' || count(*) || ')' FROM encounters
         WHERE visit_type IS NOT NULL GROUP BY visit_type
         ORDER BY count(*) DESC, visit_type LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of admission_date.
-- Why:  sets the month for Q1 and Q4 and starts the clock for Q3.
SELECT 'admission_date',
       pg_typeof(min(admission_date))::text,
       count(*),
       count(*) - count(admission_date),
       count(DISTINCT admission_date),
       count(admission_date) - count(DISTINCT admission_date),
       min(admission_date)::text,
       max(admission_date)::text,
       (SELECT admission_date || ' (' || count(*) || ')' FROM encounters
         WHERE admission_date IS NOT NULL GROUP BY admission_date
         ORDER BY count(*) DESC, admission_date LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of discharge_date (blank where the visit was never closed).
-- Why:  Q3's 30-day clock starts at discharge; blanks and wrong dates break it.
SELECT 'discharge_date',
       pg_typeof(min(discharge_date))::text,
       count(*),
       count(*) - count(discharge_date),
       count(DISTINCT discharge_date),
       count(discharge_date) - count(DISTINCT discharge_date),
       min(discharge_date)::text,
       max(discharge_date)::text,
       (SELECT discharge_date || ' (' || count(*) || ')' FROM encounters
         WHERE discharge_date IS NOT NULL GROUP BY discharge_date
         ORDER BY count(*) DESC, discharge_date LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of admission_source (how the patient arrived).
-- Why:  'transfer' arrivals matter for Q3's transfer hole; plausibility is tested in field reliability (FLD-18, FLD-19).
SELECT 'admission_source',
       pg_typeof(min(admission_source))::text,
       count(*),
       count(*) - count(admission_source),
       count(DISTINCT admission_source),
       count(admission_source) - count(DISTINCT admission_source),
       min(admission_source),
       max(admission_source),
       (SELECT admission_source || ' (' || count(*) || ')' FROM encounters
         WHERE admission_source IS NOT NULL GROUP BY admission_source
         ORDER BY count(*) DESC, admission_source LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of discharge_disposition (how the visit ended: home, transferred, expired...).
-- Why:  Q3 needs it to exclude planned returns, deaths and transfers.
SELECT 'discharge_disposition',
       pg_typeof(min(discharge_disposition))::text,
       count(*),
       count(*) - count(discharge_disposition),
       count(DISTINCT discharge_disposition),
       count(discharge_disposition) - count(DISTINCT discharge_disposition),
       min(discharge_disposition),
       max(discharge_disposition),
       (SELECT discharge_disposition || ' (' || count(*) || ')' FROM encounters
         WHERE discharge_disposition IS NOT NULL GROUP BY discharge_disposition
         ORDER BY count(*) DESC, discharge_disposition LIMIT 1)
FROM encounters
UNION ALL
-- What: profile of specialty_id (a copy written by the front end, not derived from the provider).
-- Why:  one candidate for "which specialty" in Q1, Q3 and Q4; compared with the provider's in ENC-16.
SELECT 'specialty_id',
       pg_typeof(min(specialty_id))::text,
       count(*),
       count(*) - count(specialty_id),
       count(DISTINCT specialty_id),
       count(specialty_id) - count(DISTINCT specialty_id),
       min(specialty_id)::text,
       max(specialty_id)::text,
       (SELECT specialty_id || ' (' || count(*) || ')' FROM encounters
         WHERE specialty_id IS NOT NULL GROUP BY specialty_id
         ORDER BY count(*) DESC, specialty_id LIMIT 1)
FROM encounters;

-- What: counts visits by visit type.
-- Why:  value breakdown (3 values); the visit-type split Q1 reports.
SELECT visit_type, count(*) AS encounters
FROM encounters
GROUP BY visit_type
ORDER BY count(*) DESC;

-- What: counts visits by admission source.
-- Why:  value breakdown (5 values).
SELECT admission_source, count(*) AS encounters
FROM encounters
GROUP BY admission_source
ORDER BY count(*) DESC;

-- What: counts visits by discharge disposition.
-- Why:  value breakdown (6 values); the counts behind Q3's holes (planned returns, transfers, deaths).
SELECT discharge_disposition, count(*) AS encounters
FROM encounters
GROUP BY discharge_disposition
ORDER BY count(*) DESC;

-- What: length of stay (discharge date minus admission date, in days) by visit type, for closed visits.
-- Why:  shows whether outpatient visits are same-day (ENC-15) and that emergency stays are as long as inpatient ones.
SELECT visit_type,
       count(*)                                                    AS closed_visits,
       round(avg(discharge_date - admission_date), 2)              AS avg_days,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY discharge_date - admission_date) AS median_days,
       min(discharge_date - admission_date)                        AS min_days,
       max(discharge_date - admission_date)                        AS max_days
FROM encounters
WHERE discharge_date IS NOT NULL
GROUP BY visit_type
ORDER BY visit_type;

-- What: department filled or blank, before and after 2025-07-01 (the system upgrade).
-- Why:  shows department is blank exactly before the upgrade and always filled after it (ENC-03, ENC-04).
SELECT CASE WHEN admission_date < :'upgrade_date'::date THEN 'before ' || :'upgrade_date'
            ELSE 'from ' || :'upgrade_date' END AS period,
       count(*)                                 AS encounters,
       count(department_id)                     AS department_filled,
       count(*) - count(department_id)          AS department_blank,
       min(admission_date)                      AS first_admission,
       max(admission_date)                      AS last_admission
FROM encounters
GROUP BY 1
ORDER BY 1;

-- What: visits per admission month, split by visit type.
-- Why:  shows the 24 months are complete and volumes steady (no missing or partial months).
SELECT to_char(date_trunc('month', admission_date), 'YYYY-MM') AS month,
       count(*)                                         AS encounters,
       count(*) FILTER (WHERE visit_type = 'outpatient') AS outpatient,
       count(*) FILTER (WHERE visit_type = 'inpatient')  AS inpatient,
       count(*) FILTER (WHERE visit_type = 'emergency')  AS emergency
FROM encounters
GROUP BY 1
ORDER BY 1;

-- What: visits per patient: average, median and maximum.
-- Why:  context for readmissions: how often patients come back in two years.
SELECT round(avg(n), 2) AS avg_visits_per_patient,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY n) AS median_visits,
       max(n) AS max_visits
FROM (SELECT patient_id, count(*) AS n FROM encounters GROUP BY patient_id) x;
