-- =====================================================================================
-- File:    reporting/queries/from_fact/q1_specialty_workload.sql
-- Note:    Straight from the fact table, kept for comparison. The live query reads the pre-computed
--          table instead (reporting/queries/q1_specialty_workload.sql, ADR 0003); both give identical answers.
-- Purpose: Q1 Specialty workload: visits and distinct patients by specialty (at the time), visit type
--          and month, answered from the reporting star schema.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x reporting reporting/queries/from_fact/q1_specialty_workload.sql q1_from_fact
--          answers: reporting/results/<scale>/from_fact/q1_specialty_workload.csv
-- Rules:   (ADR 0001)
--   - Specialty = the specialty AT THE TIME, already chosen on each fact row by the SPA-10 rule
--     (department where recorded, else the provider's Type 2 row on the admission date, else the visit's
--     own specialty for unknown providers). No rule is re-applied here.
--   - Visits = visits with at least one diagnosis, procedure or bill. Empty visits (REL-06) are shown
--     in their own column, so the workload can be read with or without them. The 261 empty duplicate
--     copies (ENC-11) are not in the fact at all.
--   - Distinct patients = distinct people: duplicate patient copies are merged (PAT-01). Visits by
--     unknown patients (ENC-01) count as one "unknown patient" per group.
--   - Month = month of admission.
-- =====================================================================================

-- What: per specialty at the time, visit type and admission month: visits, distinct patients, and the
--       empty visits beside them.
-- Why:  the Q1 table leadership asked for ("how busy is each specialty, month by month").
SELECT s.specialty_name                                                  AS specialty,
       f.visit_type,
       d.year_month                                                      AS month,
       count(*) FILTER (WHERE NOT f.is_empty_visit)                      AS encounters,
       count(DISTINCT f.patient_key) FILTER (WHERE NOT f.is_empty_visit) AS distinct_patients,
       count(*) FILTER (WHERE f.is_empty_visit)                          AS empty_encounters
FROM reporting.fact_encounter f
JOIN reporting.dim_specialty s ON s.specialty_key = f.specialty_key
JOIN reporting.dim_date d      ON d.date_key      = f.admission_date_key
GROUP BY s.specialty_name, f.visit_type, d.year_month
ORDER BY s.specialty_name, f.visit_type, d.year_month;
