-- =====================================================================================
-- File:    baseline/queries/q4_revenue.sql
-- Purpose: Q4 Revenue by specialty by month, from billing, answered against the clinical schema exactly
--          as delivered. Reports BOTH charged and collected, so no choice is hidden.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x clinical baseline/queries/q4_revenue.sql q4
--          (the harness sets search_path; by hand, prefix: SET search_path TO clinical, public;)
-- Assumptions (as-is baseline: no cleaning, no duplicate removal):
--   - Charged = sum of charge_amount; collected = sum of paid_amount (the evidence of payment). The
--     payment_status column is not used: it contradicts the amounts on 60% of bills (BIL-10).
--   - Month = month of billed_at, which always equals the admission date (BIL-11).
--   - Window: every bill in the extract, no date filter (billed 2024-09-01 to 2026-08-31 inclusive).
--   - encounters.specialty_id is never NULL (encounters profile: 0 nulls), so the inner join to
--     specialties drops no bill whose visit exists.
--   - Specialty by the same rule as Q1 (department name where recorded, else provider's specialty, else
--     the visit's own specialty_id for unknown providers), through the bill's visit.
--   - Bills join to their visit with an inner join, so the bills for visits that don't exist (BIL-03, 311 at 1×)
--     drop out: they have no specialty. Duplicate bills (BIL-01, 420 at 1×) and negative charges (BIL-04, 141 at 1×)
--     are included as stored.
-- =====================================================================================

-- What: number of bills, total charged and total collected per specialty and billing month.
-- Why:  the Q4 table ("where does the money come from"), with both meanings of revenue side by side.
SELECT coalesce(d.department_name, ps.specialty_name, vs.specialty_name) AS specialty,
       date_trunc('month', b.billed_at)::date                          AS month,
       count(*)                                                        AS bills,
       sum(b.charge_amount)                                            AS charged,
       sum(b.paid_amount)                                              AS collected
FROM billing b
JOIN      encounters  e  ON e.encounter_id  = b.encounter_id
LEFT JOIN departments d  ON d.department_id = e.department_id
LEFT JOIN providers   p  ON p.provider_id   = e.provider_id
LEFT JOIN specialties ps ON ps.specialty_id = p.specialty_id
JOIN      specialties vs ON vs.specialty_id = e.specialty_id
GROUP BY 1, 2
ORDER BY 1, 2;
