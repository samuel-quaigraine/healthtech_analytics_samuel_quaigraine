-- =====================================================================================
-- File:    findings/relationships/relationships_exports.sql
-- Purpose: Eight CSV exports that show how the clinical tables link together, so the links can
--          be opened in a spreadsheet rather than only counted.
-- Access:  Read-only. Only SELECTs inside COPY ... TO STDOUT; nothing in the database is changed.
-- Run:     ./scripts/export_relationships.sh   (writes findings/relationships/exports/*.csv)
--          Each block below starts with a line "-- Export: <name>.csv"; the script runs each block
--          on its own and saves its output under that name. Running this whole file with
--          scripts/psql.sh also works, but prints all eight CSVs one after another.
-- Rules:   Visits are always counted with COUNT(DISTINCT encounter_id), so copied rows can't inflate them.
--          ICD-10 codes are shown in standard form: dot restored after the 3rd character (I639 -> I63.9).
--          No patient names or dates of birth: IDs and aggregates only.
--          COPY (query) TO STDOUT is used instead of psql's \copy because \copy must fit on one line;
--          the output is the same CSV.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- Export: diagnosis_procedure_pairs.csv
-- What: every diagnosis-procedure combination with how many visits have both, and how many would be
--       expected if diagnoses and procedures were paired at random; lift = actual / expected.
-- Why:  the Q2 picture. Lift near 1 means "no more often than chance"; well above 1 is a real pattern.
--       The base is the visits that have at least one diagnosis AND one procedure (Q2 can only see
--       those), and visits_with_diagnosis / visits_with_procedure are counted within that base.
COPY (
    WITH
    -- What: each visit's distinct conditions, by standard code.
    -- Why:  a condition repeated on a visit (copied row or undotted spelling) must count once.
    visit_diagnoses AS (
        SELECT DISTINCT encounter_id,
               CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
                    THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
                    ELSE icd10_code END AS icd10_code,
               icd10_description
        FROM diagnoses
    ),
    -- What: each visit's distinct procedures.
    -- Why:  the treatment side of the pairs.
    visit_procedures AS (
        SELECT DISTINCT encounter_id, cpt_code, cpt_description
        FROM procedures
    ),
    -- What: the visits that have at least one diagnosis and at least one procedure.
    -- Why:  the base for "expected if random"; visits without both can't form a pair.
    base_visits AS (
        SELECT encounter_id FROM visit_diagnoses
        INTERSECT
        SELECT encounter_id FROM visit_procedures
    ),
    -- What: per condition, the number of base visits that have it.
    -- Why:  one half of the expected-count formula.
    diagnosis_totals AS (
        SELECT icd10_code, icd10_description, count(DISTINCT encounter_id) AS visits_with_diagnosis
        FROM visit_diagnoses
        WHERE encounter_id IN (SELECT encounter_id FROM base_visits)
        GROUP BY icd10_code, icd10_description
    ),
    -- What: per procedure, the number of base visits that have it.
    -- Why:  the other half of the expected-count formula.
    procedure_totals AS (
        SELECT cpt_code, cpt_description, count(DISTINCT encounter_id) AS visits_with_procedure
        FROM visit_procedures
        WHERE encounter_id IN (SELECT encounter_id FROM base_visits)
        GROUP BY cpt_code, cpt_description
    ),
    -- What: per condition-procedure pair, the number of visits that have both.
    -- Why:  the actual count that lift compares with chance.
    pairs AS (
        SELECT d.icd10_code, p.cpt_code, count(DISTINCT d.encounter_id) AS visits_together
        FROM visit_diagnoses d
        JOIN visit_procedures p ON p.encounter_id = d.encounter_id
        GROUP BY d.icd10_code, p.cpt_code
    )
    SELECT dt.icd10_code,
           dt.icd10_description,
           pt.cpt_code,
           pt.cpt_description,
           coalesce(pr.visits_together, 0)                                          AS visits_together,
           dt.visits_with_diagnosis,
           pt.visits_with_procedure,
           round(dt.visits_with_diagnosis::numeric * pt.visits_with_procedure
                 / (SELECT count(*) FROM base_visits), 1)                          AS expected_if_random,
           round(coalesce(pr.visits_together, 0)
                 / (dt.visits_with_diagnosis::numeric * pt.visits_with_procedure
                    / (SELECT count(*) FROM base_visits)), 3)                      AS lift
    FROM diagnosis_totals dt
    CROSS JOIN procedure_totals pt
    LEFT JOIN pairs pr ON pr.icd10_code = dt.icd10_code AND pr.cpt_code = pt.cpt_code
    ORDER BY lift DESC, dt.icd10_code, pt.cpt_code
) TO STDOUT WITH (FORMAT csv, HEADER);

-- Export: diagnosis_codes.csv
-- What: one row per code as stored, next to its standard form, with rows, visits, and its share of
--       that condition's rows.
-- Why:  shows exactly how much of each condition hides under the undotted spelling (DIA-01).
COPY (
    WITH
    -- What: every diagnosis row with its raw and standard code.
    -- Why:  lets each raw spelling be compared with the condition it belongs to.
    coded AS (
        SELECT icd10_code AS icd10_code_raw,
               CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
                    THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
                    ELSE icd10_code END AS icd10_code_std,
               icd10_description,
               encounter_id
        FROM diagnoses
    )
    SELECT icd10_code_raw,
           icd10_code_std,
           icd10_description,
           count(*)                                                           AS rows,
           count(DISTINCT encounter_id)                                       AS visits,
           round(count(*)::numeric / sum(count(*)) OVER (PARTITION BY icd10_code_std), 3)
                                                                              AS share_of_that_condition
    FROM coded
    GROUP BY icd10_code_raw, icd10_code_std, icd10_description
    ORDER BY icd10_code_std, icd10_code_raw
) TO STDOUT WITH (FORMAT csv, HEADER);

-- Export: procedure_codes.csv
-- What: one row per procedure code with rows, visits, and visits split by visit type.
-- Why:  shows how little procedures depend on visit type (only chemotherapy leans inpatient).
COPY (
    SELECT p.cpt_code,
           p.cpt_description,
           count(*)                                                               AS rows,
           count(DISTINCT p.encounter_id)                                         AS visits,
           count(DISTINCT p.encounter_id) FILTER (WHERE e.visit_type = 'outpatient') AS outpatient,
           count(DISTINCT p.encounter_id) FILTER (WHERE e.visit_type = 'inpatient')  AS inpatient,
           count(DISTINCT p.encounter_id) FILTER (WHERE e.visit_type = 'emergency')  AS emergency
    FROM procedures p
    JOIN encounters e ON e.encounter_id = p.encounter_id
    GROUP BY p.cpt_code, p.cpt_description
    ORDER BY p.cpt_code
) TO STDOUT WITH (FORMAT csv, HEADER);

-- Export: visit_coverage_by_month.csv
-- What: per admission month and visit type, how many visits have a diagnosis, a procedure, a bill,
--       or none of the three.
-- Why:  if empty visits were late-arriving data they would pile up in the last months; this shows
--       whether gaps cluster in time (REL-07).
COPY (
    WITH
    -- What: the distinct visits that have a diagnosis, a procedure, a bill; each table read once.
    -- Why:  joining to these lists is fast; a lookup per visit would rescan the child tables.
    diagnosed AS (SELECT DISTINCT encounter_id FROM diagnoses),
    treated   AS (SELECT DISTINCT encounter_id FROM procedures),
    billed    AS (SELECT DISTINCT encounter_id FROM billing),
    -- What: every visit with its month, type and three yes/no coverage flags.
    -- Why:  the export is a count of these flags per month and type.
    flags AS (
        SELECT e.encounter_id,
               to_char(date_trunc('month', e.admission_date), 'YYYY-MM') AS month,
               e.visit_type,
               d.encounter_id IS NOT NULL AS has_diagnosis,
               t.encounter_id IS NOT NULL AS has_procedure,
               b.encounter_id IS NOT NULL AS has_bill
        FROM encounters e
        LEFT JOIN diagnosed d ON d.encounter_id = e.encounter_id
        LEFT JOIN treated   t ON t.encounter_id = e.encounter_id
        LEFT JOIN billed    b ON b.encounter_id = e.encounter_id
    )
    SELECT month,
           visit_type,
           count(DISTINCT encounter_id)                                  AS visits,
           count(DISTINCT encounter_id) FILTER (WHERE has_diagnosis)     AS with_diagnosis,
           count(DISTINCT encounter_id) FILTER (WHERE has_procedure)     AS with_procedure,
           count(DISTINCT encounter_id) FILTER (WHERE has_bill)          AS with_bill,
           count(DISTINCT encounter_id) FILTER (WHERE NOT has_diagnosis AND NOT has_procedure
                                                  AND NOT has_bill)      AS empty_visits
    FROM flags
    GROUP BY month, visit_type
    ORDER BY month, visit_type
) TO STDOUT WITH (FORMAT csv, HEADER);

-- Export: children_per_visit.csv
-- What: how many visits have each combination of diagnosis rows, procedure rows and bill rows, by
--       visit type.
-- Why:  shows the one-to-many shape the reporting layer must handle: joining diagnoses and
--       procedures to a visit multiplies its rows, so visit counts must stay distinct.
COPY (
    WITH
    -- What: diagnosis, procedure and bill rows counted per visit, each table read once.
    -- Why:  counting per visit with a lookup per row would rescan the child tables for every visit
    --       (they have no index on encounter_id), which takes hours.
    diagnosis_counts AS (SELECT encounter_id, count(*) AS n FROM diagnoses  GROUP BY encounter_id),
    procedure_counts AS (SELECT encounter_id, count(*) AS n FROM procedures GROUP BY encounter_id),
    bill_counts      AS (SELECT encounter_id, count(*) AS n FROM billing    GROUP BY encounter_id),
    -- What: each visit with its number of diagnosis, procedure and bill rows (0 when it has none).
    -- Why:  the export groups visits by these three numbers.
    per_visit AS (
        SELECT e.encounter_id,
               e.visit_type,
               coalesce(dc.n, 0) AS diagnoses_per_visit,
               coalesce(pc.n, 0) AS procedures_per_visit,
               coalesce(bc.n, 0) AS bills_per_visit
        FROM encounters e
        LEFT JOIN diagnosis_counts dc ON dc.encounter_id = e.encounter_id
        LEFT JOIN procedure_counts pc ON pc.encounter_id = e.encounter_id
        LEFT JOIN bill_counts      bc ON bc.encounter_id = e.encounter_id
    )
    SELECT visit_type,
           diagnoses_per_visit,
           procedures_per_visit,
           bills_per_visit,
           count(DISTINCT encounter_id) AS visits
    FROM per_visit
    GROUP BY visit_type, diagnoses_per_visit, procedures_per_visit, bills_per_visit
    ORDER BY visit_type, diagnoses_per_visit, procedures_per_visit, bills_per_visit
) TO STDOUT WITH (FORMAT csv, HEADER);

-- Export: orphan_ids.csv
-- What: every ID referenced by a child table that doesn't exist in its parent table, with how many
--       child rows reference it (anti-joins: rows with no match in the other table).
-- Why:  lists the broken links one by one (REL-02); shows they sit in their own ID ranges.
COPY (
    SELECT 'encounters' AS child_table, 'patient_id' AS "column", e.patient_id AS missing_id,
           count(*) AS rows_referencing
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM patients p WHERE p.patient_id = e.patient_id)
    GROUP BY e.patient_id
    UNION ALL
    SELECT 'encounters', 'provider_id', e.provider_id, count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)
    GROUP BY e.provider_id
    UNION ALL
    SELECT 'diagnoses', 'encounter_id', d.encounter_id, count(*)
    FROM diagnoses d
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = d.encounter_id)
    GROUP BY d.encounter_id
    UNION ALL
    SELECT 'procedures', 'encounter_id', p.encounter_id, count(*)
    FROM procedures p
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = p.encounter_id)
    GROUP BY p.encounter_id
    UNION ALL
    SELECT 'procedures', 'provider_id', p.provider_id, count(*)
    FROM procedures p
    WHERE NOT EXISTS (SELECT 1 FROM providers pr WHERE pr.provider_id = p.provider_id)
    GROUP BY p.provider_id
    UNION ALL
    SELECT 'billing', 'encounter_id', b.encounter_id, count(*)
    FROM billing b
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id)
    GROUP BY b.encounter_id
    ORDER BY 1, 2, 3
) TO STDOUT WITH (FORMAT csv, HEADER);

-- Export: provider_workload.csv
-- What: one row per provider: specialty, current department and hospital, visits, distinct patients,
--       first and last visit, and the departments their visits were recorded in.
-- Why:  links providers to their activity; more than one department in the last column is the raw
--       evidence of a department move (provider history topic).
COPY (
    SELECT p.provider_id,
           p.full_name,
           s.specialty_name,
           d.department_name                                  AS current_department,
           d.hospital_name,
           count(DISTINCT e.encounter_id)                     AS visits,
           count(DISTINCT e.patient_id)                       AS distinct_patients,
           min(e.admission_date)                              AS first_visit,
           max(e.admission_date)                              AS last_visit,
           string_agg(DISTINCT e.department_id::text, ';')    AS departments_seen_in_encounters
    FROM providers p
    LEFT JOIN specialties s ON s.specialty_id  = p.specialty_id
    LEFT JOIN departments d ON d.department_id = p.department_id
    LEFT JOIN encounters  e ON e.provider_id   = p.provider_id
    GROUP BY p.provider_id, p.full_name, s.specialty_name, d.department_name, d.hospital_name
    ORDER BY p.provider_id
) TO STDOUT WITH (FORMAT csv, HEADER);

-- Export: specialty_hospital_matrix.csv
-- What: every specialty in every hospital, with the department that provides it (blank if none) and
--       the visits recorded in that department.
-- Why:  makes Tema General's three missing services visible (DEP-07). Visits count only from
--       2025-07-01, because encounters record a department only since then (ENC-03).
COPY (
    SELECT s.specialty_name,
           h.hospital_name,
           d.department_id,
           count(DISTINCT e.encounter_id) AS visits
    FROM specialties s
    CROSS JOIN (SELECT DISTINCT hospital_id, hospital_name FROM departments) h
    LEFT JOIN departments d
           ON d.hospital_id = h.hospital_id
          AND lower(trim(d.department_name)) = lower(trim(s.specialty_name))
    LEFT JOIN encounters e ON e.department_id = d.department_id
    GROUP BY s.specialty_id, s.specialty_name, h.hospital_id, h.hospital_name, d.department_id
    ORDER BY s.specialty_id, h.hospital_id
) TO STDOUT WITH (FORMAT csv, HEADER);
