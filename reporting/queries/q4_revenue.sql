-- =====================================================================================
-- File:    reporting/queries/q4_revenue.sql
-- Purpose: Q4 Revenue by specialty (at the time) by month, charged and collected side by side, read from
--          the pre-computed table C4, with one reconciliation line for bills on missing visits.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_12x reporting reporting/queries/q4_revenue.sql q4
-- Rules:   as reporting/queries/from_fact/q4_revenue.sql (ADR 0001): charged (signs corrected, BIL-04) and
--          collected (paid_amount), never payment_status (BIL-10); duplicate bills left out (BIL-01); month
--          of admission (BIL-11); specialty at the time (SPA-10); last line = bills for visits that don't
--          exist (BIL-03), from the quality log. C4 is rebuilt by every refresh (ADR 0003) and gives exactly
--          the same answer as the fact version.
-- =====================================================================================

-- What: per specialty and month: visits billed, bills, charged, collected and the share collected; then
--       one line for the bills on visits that don't exist.
-- Why:  the Q4 table ("where does the money come from"), with both meanings of revenue and nothing hidden.
SELECT specialty, month, visits_billed, bills, charged, collected,
       round(100.0 * collected / nullif(charged, 0), 1) AS collected_pct
FROM (
    -- What: money per specialty at the time and admission month, from C4.
    -- Why:  the body of the Q4 table.
    SELECT s.specialty_name  AS specialty,
           a.year_month      AS month,
           a.visits_billed,
           a.bills,
           a.charged,
           a.collected,
           0                 AS line_order
    FROM reporting.agg_monthly_revenue a
    JOIN reporting.dim_specialty s ON s.specialty_key = a.specialty_key
    UNION ALL
    -- What: the bills whose visit doesn't exist, as one line (no specialty or month to place them under).
    -- Why:  the reconciliation line promised in ADR 0001, so the report's totals match the billing system.
    SELECT 'Bills for visits that don''t exist (BIL-03)', 'all months', 0, count(*),
           sum(q.charge_amount), sum(q.paid_amount), 1
    FROM reporting.quality_log q
    WHERE q.rule_id = 'R-25'
) AS revenue
ORDER BY line_order, specialty, month;
