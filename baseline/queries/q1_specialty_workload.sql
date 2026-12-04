-- =====================================================================================
-- File:    baseline/queries/q1_specialty_workload.sql
-- Purpose: Q1 Specialty workload: encounters and distinct patients by specialty, visit type and
--          month, answered against the clinical schema exactly as delivered.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q1_specialty_workload.sql q1
--          (the harness sets search_path to the schema, so the same file also runs on clinical_indexed;
--          to run it by hand, prefix: SET search_path TO clinical, public;)
-- Assumptions (as-is baseline: no cleaning, no duplicate removal):
--   - Specialty = the department's name where the visit records one (from 2025-07-01, where the
--     provider worked at the time), otherwise the provider's specialty (current only: the schema keeps
--     no history), otherwise the visit's own specialty_id (only for the visits by unknown
--     providers: 240 at 1×). The visit's specialty_id is not used for known providers: it is the provider's
--     current specialty copied onto past visits (PHX-13, SPA-06). Rebuilding the specialty at the time
--     before July 2025 needs the provider history backfill, which belongs to the reporting layer (ADR 0004).
--   - Every visit counts, including duplicates (ENC-11) and empty visits (REL-03).
--   - Distinct patients are counted on patient_id as stored, so duplicate patients (PAT-01) count twice.
--   - Month = month of admission.
--   - Window: every visit in the extract, no date filter. Admissions run 2024-09-01 to 2026-08-31 inclusive
--     (findings/output/encounters_profile.txt).
--   - encounters.specialty_id is never NULL (encounters profile: 0 nulls), so the inner join to
--     specialties drops no visit.
-- =====================================================================================

-- What: counts visits and distinct patients per specialty, visit type and admission month.
-- Why:  the Q1 table leadership asked for ("how busy is each specialty, month by month").
SELECT coalesce(d.department_name, ps.specialty_name, vs.specialty_name) AS specialty,
       e.visit_type,
       date_trunc('month', e.admission_date)::date                     AS month,
       count(*)                                                        AS encounters,
       count(DISTINCT e.patient_id)                                    AS distinct_patients
FROM encounters e
LEFT JOIN departments d  ON d.department_id = e.department_id
LEFT JOIN providers   p  ON p.provider_id   = e.provider_id
LEFT JOIN specialties ps ON ps.specialty_id = p.specialty_id
JOIN      specialties vs ON vs.specialty_id = e.specialty_id
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;
