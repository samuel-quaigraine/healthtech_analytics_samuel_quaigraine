-- =====================================================================================
-- File:    experiments/indexing/forced_index.sql
-- Purpose: Check whether the planner was right to ignore the new indexes: rerun Q2 and Q3 on
--          clinical_indexed with sequential scans discouraged, and save their plans.
-- Access:  Read-only. Two EXPLAIN ANALYZE runs (which execute the queries but change nothing) and
--          session-only settings that vanish when psql exits; no server setting is changed.
-- Run:     DB=healthtech_4x ./scripts/psql.sh experiments/indexing/forced_index.sql \
--            > experiments/indexing/results/4x/forced_index_output.txt
-- Why:     in every indexed benchmark plan the indexes went unused (full table scans instead). If the
--          forced index plans are slower, the indexes can't help these questions however they are used.
-- =====================================================================================

-- What: points this session at the indexed copy and caps each query at 15 minutes.
-- Why:  never touches clinical; the cap stops a runaway forced plan.
SET search_path TO clinical_indexed, public;
SET statement_timeout = '15min';

-- What: tells the planner, for this session only, to avoid sequential (full) table scans and hash joins
--       wherever an alternative exists.
-- Why:  forces the planner to use the new indexes, to see what they would cost if it did.
SET enable_seqscan = off;
SET enable_hashjoin = off;

\echo '===== Q3 readmissions with the indexes forced ====='
-- What: Q3 exactly as in baseline/queries/q3_readmissions.sql, with its plan and real timings.
-- Why:  Q3's self-join is the index's best case (patient = , admission date in a range).
EXPLAIN (ANALYZE, BUFFERS)
WITH discharges AS (
    -- What: every closed visit with its specialty (department, else provider, else visit specialty).
    -- Why:  each one can start a 30-day readmission window.
    SELECT e.encounter_id, e.patient_id, e.discharge_date,
           coalesce(d.department_name, ps.specialty_name, vs.specialty_name) AS specialty
    FROM encounters e
    LEFT JOIN departments d  ON d.department_id = e.department_id
    LEFT JOIN providers   p  ON p.provider_id   = e.provider_id
    LEFT JOIN specialties ps ON ps.specialty_id = p.specialty_id
    JOIN      specialties vs ON vs.specialty_id = e.specialty_id
    WHERE e.discharge_date IS NOT NULL
),
flagged AS (
    -- What: each discharge flagged true if the same patient has another visit within 0-30 days.
    -- Why:  this self-join is the part the patient-and-date index was built to speed up.
    SELECT ds.encounter_id, ds.specialty, count(n.encounter_id) > 0 AS readmitted
    FROM discharges ds
    LEFT JOIN encounters n
           ON n.patient_id = ds.patient_id
          AND n.encounter_id <> ds.encounter_id
          AND n.admission_date BETWEEN ds.discharge_date AND ds.discharge_date + 30
    GROUP BY ds.encounter_id, ds.specialty
)
SELECT specialty, count(*) AS discharges, count(*) FILTER (WHERE readmitted) AS readmissions,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 1) AS readmission_rate_pct
FROM flagged
GROUP BY specialty
ORDER BY specialty;

\echo '===== Q2 conditions and treatments with the indexes forced ====='
-- What: Q2 exactly as in baseline/queries/q2_conditions_treatments.sql, with its plan and real timings.
-- Why:  Q2's join on encounter_id is what the two covering indexes were built for.
EXPLAIN (ANALYZE, BUFFERS)
SELECT dx.icd10_code, dx.icd10_description, px.cpt_code, px.cpt_description,
       count(DISTINCT dx.encounter_id) AS visits
FROM diagnoses dx
JOIN procedures px ON px.encounter_id = dx.encounter_id
GROUP BY dx.icd10_code, dx.icd10_description, px.cpt_code, px.cpt_description
ORDER BY visits DESC, dx.icd10_code, px.cpt_code;
