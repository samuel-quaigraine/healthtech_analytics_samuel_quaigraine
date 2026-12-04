-- =====================================================================================
-- File:    reporting/queries/q1_specialty_workload.sql
-- Purpose: Q1 Specialty workload: visits and distinct patients by specialty (at the time), visit type and
--          month, read from the pre-computed table C1 (agg_monthly_workload).
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_12x reporting reporting/queries/q1_specialty_workload.sql q1
--          answers: reporting/export_answers.sh (writes reporting/results/<scale>/q1_specialty_workload.csv)
-- Rules:   as reporting/queries/from_fact/q1_specialty_workload.sql (ADR 0001): specialty at the time
--          (SPA-10); visits with a diagnosis, procedure or bill, with empty visits in their own column;
--          distinct people (duplicate patients merged, PAT-01); month of admission. C1 is rebuilt by every
--          refresh (ADR 0003) and gives exactly the same answer as the fact-table version.
-- =====================================================================================

-- What: the Q1 table from C1, with the specialty's name.
-- Why:  "how busy is each specialty, month by month", in milliseconds instead of seconds.
SELECT s.specialty_name     AS specialty,
       a.visit_type,
       a.year_month         AS month,
       a.encounters,
       a.distinct_patients,
       a.empty_encounters
FROM reporting.agg_monthly_workload a
JOIN reporting.dim_specialty s ON s.specialty_key = a.specialty_key
ORDER BY s.specialty_name, a.visit_type, a.year_month;
