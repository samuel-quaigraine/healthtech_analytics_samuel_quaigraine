-- =====================================================================================
-- File:    reporting/queries/from_fact/q4_revenue.sql
-- Note:    Straight from the fact table, kept for comparison. The live query reads the pre-computed
--          table instead (reporting/queries/q4_revenue.sql, ADR 0003); both give identical answers.
-- Purpose: Q4 Revenue by specialty (at the time) by month, charged and collected side by side, answered
--          from the reporting star schema, with one reconciliation line for bills on missing visits.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x reporting reporting/queries/from_fact/q4_revenue.sql q4_from_fact
-- Rules:   (ADR 0001)
--   - Charged = what was billed (sign of negative charges corrected, BIL-04); collected = what was
--     actually paid (paid_amount). payment_status is never used: it contradicts the money on 60% of
--     bills (BIL-10). Duplicate bills (BIL-01) are already left out.
--   - Month = admission month (every bill is dated on its visit's admission day, BIL-11).
--   - Specialty = the specialty at the time on each fact row (SPA-10).
--   - Last line: the bills for visits that don't exist (BIL-03), which have no specialty or month, from
--     the quality log; with it, the totals reconcile with clinical.billing (reporting/checks/05_money.sql).
-- =====================================================================================

-- What: per specialty and month: visits billed, bills, charged, collected and the share collected; then
--       one line for the bills on visits that don't exist.
-- Why:  the Q4 table ("where does the money come from"), with both meanings of revenue and nothing hidden.
SELECT specialty, month, visits_billed, bills, charged, collected,
       round(100.0 * collected / nullif(charged, 0), 1) AS collected_pct
FROM (
    -- What: money per specialty at the time and admission month, from the fact table.
    -- Why:  the body of the Q4 table.
    SELECT s.specialty_name                              AS specialty,
           d.year_month                                  AS month,
           count(*) FILTER (WHERE f.bill_count > 0)      AS visits_billed,
           sum(f.bill_count)                             AS bills,
           sum(f.charged_amount)                         AS charged,
           sum(f.collected_amount)                       AS collected,
           0                                             AS line_order
    FROM reporting.fact_encounter f
    JOIN reporting.dim_specialty s ON s.specialty_key = f.specialty_key
    JOIN reporting.dim_date d      ON d.date_key      = f.admission_date_key
    GROUP BY s.specialty_name, d.year_month
    UNION ALL
    -- What: the bills whose visit doesn't exist, as one line (no specialty or month to place them under).
    -- Why:  the reconciliation line promised in ADR 0001, so the report's totals match the billing system.
    SELECT 'Bills for visits that don''t exist (BIL-03)', 'all months', 0, count(*),
           sum(q.charge_amount), sum(q.paid_amount), 1
    FROM reporting.quality_log q
    WHERE q.rule_id = 'R-25'
) AS revenue
ORDER BY line_order, specialty, month;
