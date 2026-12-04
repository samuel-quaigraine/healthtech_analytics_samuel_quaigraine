-- =====================================================================================
-- File:    baseline/queries/q3_readmissions.sql
-- Purpose: Q3 30-day readmission rate by specialty, answered against the clinical schema exactly as
--          delivered, using the brief's definition literally.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q3_readmissions.sql q3
--          (the harness sets search_path; by hand, prefix: SET search_path TO clinical, public;)
-- Assumptions (as-is baseline: no cleaning, no exclusions):
--   - Definition exactly as given: "a discharge followed by a new encounter for the same patient within
--     30 days". Every closed visit (with a discharge date) is a discharge; it counts as readmitted if
--     ANY other visit of the same patient is admitted 0 to 30 days after that discharge. This is the
--     "any later visit, 0-30 days" reading in RDM-03 (25.0% at 1x).
--   - No exclusions: planned returns, deaths, transfers, outpatient visits, duplicates, empty visits and
--     the last 30 days are all counted. Every one of these holes is documented with counts in
--     findings/readmission (RDM-01..18); the fixes belong to ADR 0006.
--   - Specialty = the discharging visit's specialty, by the same rule as Q1: department name where
--     recorded, else the provider's specialty, else the visit's own specialty_id (unknown providers).
--   - Window: every discharge in the extract, no date filter. The extract ends on 2026-08-31 (the last
--     admission), so discharges in its last 30 days cannot show a return yet; that hole is RDM-15.
--   - encounters.specialty_id is never NULL (encounters profile: 0 nulls), so the inner join to
--     specialties drops no visit.
-- =====================================================================================

-- What: for each specialty, the number of discharges, how many were followed by a new visit of the same
--       patient within 30 days, and the rate.
-- Why:  the Q3 answer ("which specialties keep readmitting patients"), on the literal definition.
WITH
-- What: every closed visit (a discharge) with its patient, discharge date and specialty.
-- Why:  the starting points of the 30-day window.
discharges AS (
    SELECT e.encounter_id,
           e.patient_id,
           e.discharge_date,
           coalesce(d.department_name, ps.specialty_name, vs.specialty_name) AS specialty
    FROM encounters e
    LEFT JOIN departments d  ON d.department_id = e.department_id
    LEFT JOIN providers   p  ON p.provider_id   = e.provider_id
    LEFT JOIN specialties ps ON ps.specialty_id = p.specialty_id
    JOIN      specialties vs ON vs.specialty_id = e.specialty_id
    WHERE e.discharge_date IS NOT NULL
),
-- What: each discharge with a yes/no: does any other visit of the same patient start 0-30 days after it?
--       (a self-join on patient: the encounters table matched against itself).
-- Why:  the literal definition of a readmission.
flagged AS (
    SELECT ds.encounter_id,
           ds.specialty,
           count(n.encounter_id) > 0 AS readmitted
    FROM discharges ds
    LEFT JOIN encounters n
           ON n.patient_id = ds.patient_id
          AND n.encounter_id <> ds.encounter_id
          AND n.admission_date BETWEEN ds.discharge_date AND ds.discharge_date + 30
    GROUP BY ds.encounter_id, ds.specialty
)
SELECT specialty,
       count(*)                                                        AS discharges,
       count(*) FILTER (WHERE readmitted)                              AS readmissions,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 1) AS readmission_rate_pct
FROM flagged
GROUP BY specialty
ORDER BY specialty;
