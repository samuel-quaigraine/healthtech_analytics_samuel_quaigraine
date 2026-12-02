-- =====================================================================================
-- File:    findings/procedures/procedures_profile.sql
-- Purpose: Describe every column of clinical.procedures (nulls, distinct values, range,
--          most common value) and break down codes and procedures per visit.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/procedures/procedures_profile.sql
-- Output:  findings/output/procedures_profile.txt (feeds findings/procedures/README.md)
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "procedures" instead of "clinical.procedures".
SET search_path TO clinical, public;

-- What: one result row per column: data type, row count, blanks, distinct values, repeats,
--       smallest and largest value, and the most frequent value with how often it occurs.
-- Why:  the column table in README.md is built from this output, never typed from memory.
--       "repeated_rows" = filled-in rows that reuse a value already seen (filled rows minus distinct values);
--       "most_common" ties are broken by the smallest value.
--
-- What: profile of procedure_id, the procedure row's identifier.
-- Why:  confirms every row has its own ID.
SELECT 'procedure_id'                                  AS column_name,
       pg_typeof(min(procedure_id))::text              AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(procedure_id)                  AS null_rows,
       count(DISTINCT procedure_id)                    AS distinct_values,
       count(procedure_id) - count(DISTINCT procedure_id) AS repeated_rows,
       min(procedure_id)::text                         AS min_value,
       max(procedure_id)::text                         AS max_value,
       (SELECT procedure_id || ' (' || count(*) || ')' FROM procedures
         WHERE procedure_id IS NOT NULL GROUP BY procedure_id
         ORDER BY count(*) DESC, procedure_id LIMIT 1) AS most_common
FROM procedures
UNION ALL
-- What: profile of encounter_id, the visit the procedure belongs to.
-- Why:  Q2 pairs procedures with diagnoses through the visit; distinct values = visits with a procedure.
SELECT 'encounter_id',
       pg_typeof(min(encounter_id))::text,
       count(*),
       count(*) - count(encounter_id),
       count(DISTINCT encounter_id),
       count(encounter_id) - count(DISTINCT encounter_id),
       min(encounter_id)::text,
       max(encounter_id)::text,
       (SELECT encounter_id || ' (' || count(*) || ')' FROM procedures
         WHERE encounter_id IS NOT NULL GROUP BY encounter_id
         ORDER BY count(*) DESC, encounter_id LIMIT 1)
FROM procedures
UNION ALL
-- What: profile of cpt_code (CPT = the US procedure coding system).
-- Why:  the treatment side of Q2.
SELECT 'cpt_code',
       pg_typeof(min(cpt_code))::text,
       count(*),
       count(*) - count(cpt_code),
       count(DISTINCT cpt_code),
       count(cpt_code) - count(DISTINCT cpt_code),
       min(cpt_code),
       max(cpt_code),
       (SELECT cpt_code || ' (' || count(*) || ')' FROM procedures
         WHERE cpt_code IS NOT NULL GROUP BY cpt_code
         ORDER BY count(*) DESC, cpt_code LIMIT 1)
FROM procedures
UNION ALL
-- What: profile of cpt_description, the procedure's name.
-- Why:  should have as many values as cpt_code (PRC-01).
SELECT 'cpt_description',
       pg_typeof(min(cpt_description))::text,
       count(*),
       count(*) - count(cpt_description),
       count(DISTINCT cpt_description),
       count(cpt_description) - count(DISTINCT cpt_description),
       min(cpt_description),
       max(cpt_description),
       (SELECT cpt_description || ' (' || count(*) || ')' FROM procedures
         WHERE cpt_description IS NOT NULL GROUP BY cpt_description
         ORDER BY count(*) DESC, cpt_description LIMIT 1)
FROM procedures
UNION ALL
-- What: profile of performed_at, the date of the procedure.
-- Why:  should fall inside the visit's dates (PRC-06) and not after the end of the data (PRC-07).
SELECT 'performed_at',
       pg_typeof(min(performed_at))::text,
       count(*),
       count(*) - count(performed_at),
       count(DISTINCT performed_at),
       count(performed_at) - count(DISTINCT performed_at),
       min(performed_at)::text,
       max(performed_at)::text,
       (SELECT performed_at || ' (' || count(*) || ')' FROM procedures
         WHERE performed_at IS NOT NULL GROUP BY performed_at
         ORDER BY count(*) DESC, performed_at LIMIT 1)
FROM procedures
UNION ALL
-- What: profile of provider_id, the provider who performed the procedure.
-- Why:  compared with the visit's provider in PRC-08.
SELECT 'provider_id',
       pg_typeof(min(provider_id))::text,
       count(*),
       count(*) - count(provider_id),
       count(DISTINCT provider_id),
       count(provider_id) - count(DISTINCT provider_id),
       min(provider_id)::text,
       max(provider_id)::text,
       (SELECT provider_id || ' (' || count(*) || ')' FROM procedures
         WHERE provider_id IS NOT NULL GROUP BY provider_id
         ORDER BY count(*) DESC, provider_id LIMIT 1)
FROM procedures;

-- What: rows per procedure code with its description, and the share done on inpatient visits.
-- Why:  value breakdown (15 codes); the inpatient share hints at which procedures depend on visit type.
SELECT p.cpt_code,
       min(p.cpt_description)                     AS description,
       count(*)                                   AS procedures,
       round(100.0 * count(*) FILTER (WHERE e.visit_type = 'inpatient') / count(*), 1) AS pct_on_inpatient_visits
FROM procedures p
JOIN encounters e ON e.encounter_id = p.encounter_id
GROUP BY p.cpt_code
ORDER BY p.cpt_code;

-- What: how many visits have 1, 2 or 3 procedures.
-- Why:  shows the spread; together with diagnoses per visit it sets how many pairs Q2 sees.
SELECT procedures_on_visit, count(*) AS visits
FROM (SELECT encounter_id, count(*) AS procedures_on_visit FROM procedures GROUP BY encounter_id) x
GROUP BY 1
ORDER BY 1;
