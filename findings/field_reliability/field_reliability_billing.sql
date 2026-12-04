-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_billing.sql
-- Purpose: Field reliability of the billing columns: charge vs visit type and specialty, payment
--          status vs money received, payer vs status and payment, bill date, charge sign
--          (FLD-47 to FLD-54).
-- Access:  Read-only against clinical. Creates only temporary views, which vanish when the
--          psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_billing.sql
-- Output:  findings/output/field_reliability_billing.txt
--          Result 1: contradictions. Result 2: signal tests (from _signal_test.sql). Then crosstabs.
-- Rules:   Charge bands: under 500, 500-1,999, 2,000-4,999, 5,000 and over (positive charges only).
--          Payment bands: nothing paid, part paid, paid in full (= charge), paid more than charged.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: every bill with a positive charge whose visit exists, with its charge band and payment band,
--       plus the visit's type and specialty (temporary view).
-- Why:  the signal tests compare these bands with visit type, specialty, status and payer.
CREATE TEMP VIEW bill_bands AS
SELECT b.billing_id,
       b.payer_type,
       b.payment_status,
       e.visit_type,
       s.specialty_name,
       -- Charge bands: round amounts a reader can picture. Each band holds at least 10% of bills (the
       -- share query below prints them), enough rows for a stable signal test.
       CASE WHEN b.charge_amount < 500  THEN '1: under 500'
            WHEN b.charge_amount < 2000 THEN '2: 500-1,999'
            WHEN b.charge_amount < 5000 THEN '3: 2,000-4,999'
            ELSE '4: 5,000 and over' END                       AS charge_band,
       CASE WHEN b.paid_amount = 0               THEN 'nothing paid'
            WHEN b.paid_amount < b.charge_amount THEN 'part paid'
            WHEN b.paid_amount = b.charge_amount THEN 'paid in full'
            ELSE 'paid more than charged' END                  AS payment_band
FROM billing b
JOIN encounters e  ON e.encounter_id = b.encounter_id
JOIN specialties s ON s.specialty_id = e.specialty_id
WHERE b.charge_amount > 0;

-- What: the share of bills in each charge band.
-- Why:  backs the band choice above: every band must hold at least 10% of bills.
SELECT charge_band, count(*) AS bills, round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_of_bills
FROM bill_bands
GROUP BY charge_band
ORDER BY charge_band;

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions
-- -------------------------------------------------------------------------------------

-- What: runs every billing contradiction check, one summary row each.
-- Why:  the counts behind the contradiction verdicts.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts bills whose status contradicts the amounts (any of BIL-06 to BIL-09).
    -- Why:  status and money should tell the same story; same count as BIL-10.
    SELECT 'FLD-48' AS check_id,
           'billing: payment status contradicts the amounts (contradiction)' AS check_description,
           count(*) AS rows_found
    FROM billing
    WHERE (payment_status = 'paid'           AND paid_amount < charge_amount)
       OR (payment_status = 'outstanding'    AND paid_amount > 0)
       OR (payment_status = 'partially_paid' AND (paid_amount = 0 OR paid_amount >= charge_amount))
       OR (payment_status = 'written_off'    AND paid_amount >= charge_amount)

    UNION ALL
    -- What: counts bills whose date differs from their visit's admission date.
    -- Why:  the bill date should follow the visit; same count as BIL-11.
    SELECT 'FLD-51',
           'billing: bill date differs from the visit''s admission date (contradiction)',
           count(*)
    FROM billing b
    JOIN encounters e ON e.encounter_id = b.encounter_id
    WHERE b.billed_at <> e.admission_date

    UNION ALL
    -- What: counts bills with a negative charge.
    -- Why:  a charge can't be negative unless it is a refund; same count as BIL-04 (flipped signs).
    SELECT 'FLD-52',
           'billing: negative charge (impossible unless a refund)',
           count(*)
    FROM billing
    WHERE charge_amount < 0
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Result 2: signal tests
-- -------------------------------------------------------------------------------------

-- What: every billing pair under test, as (pair ID, group value, category value).
-- Why:  _signal_test.sql reads this view to compute chi-square, Cramer's V and the verdict.
CREATE TEMP VIEW tested_pairs AS
-- What: FLD-47: visit type against charge band.
-- Why:  an inpatient stay should cost far more than a clinic visit; a positive control that charges
--       are real.
SELECT 'FLD-47' AS check_id,
       'billing: visit type vs charge band' AS pair,
       visit_type AS group_value,
       charge_band AS category_value
FROM bill_bands
UNION ALL
-- What: FLD-49: payment status against what was actually paid.
-- Why:  "paid" bills should be paid in full, "outstanding" ones paid nothing.
SELECT 'FLD-49', 'billing: payment status vs amount paid', payment_status, payment_band
FROM bill_bands
UNION ALL
-- What: FLD-50: payer type against payment status.
-- Why:  self-pay bills would usually be outstanding or written off more often than insured ones.
SELECT 'FLD-50', 'billing: payer type vs payment status', payer_type, payment_status
FROM bill_bands
UNION ALL
-- What: FLD-53: payer type against what was actually paid.
-- Why:  insurers and self-payers usually pay differently; tests whether payer carries any signal.
SELECT 'FLD-53', 'billing: payer type vs amount paid', payer_type, payment_band
FROM bill_bands
UNION ALL
-- What: FLD-54: visit specialty against charge band.
-- Why:  Q4 reports revenue by specialty; tests whether specialty affects the charge at all.
SELECT 'FLD-54', 'billing: visit specialty vs charge band', specialty_name, charge_band
FROM bill_bands;

-- What: computes the statistics and verdict for every pair in tested_pairs.
-- Why:  the shared method, kept in one file so every table uses exactly the same maths.
\ir _signal_test.sql

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-47 crosstab: share of each visit type's bills in each charge band, with the median charge.
-- Why:  shows charges follow visit type: the evidence that the amounts are real.
SELECT bb.visit_type,
       count(*)                                                                         AS bills,
       round(100.0 * count(*) FILTER (WHERE charge_band = '1: under 500')      / count(*), 1) AS pct_under_500,
       round(100.0 * count(*) FILTER (WHERE charge_band = '2: 500-1,999')      / count(*), 1) AS pct_500_1999,
       round(100.0 * count(*) FILTER (WHERE charge_band = '3: 2,000-4,999')    / count(*), 1) AS pct_2000_4999,
       round(100.0 * count(*) FILTER (WHERE charge_band = '4: 5,000 and over') / count(*), 1) AS pct_5000_plus
FROM bill_bands bb
GROUP BY bb.visit_type
ORDER BY bb.visit_type;

-- What: FLD-49/50/53 crosstab: for each payer and status, the share of bills paid nothing, in part,
--       in full or more.
-- Why:  shows whether status or payer tell anything about the money.
SELECT CASE WHEN grouping(payer_type) = 1 THEN 'all payers' ELSE payer_type END                AS payer_type,
       CASE WHEN grouping(payment_status) = 1 THEN 'all statuses' ELSE payment_status END      AS payment_status,
       count(*)                                                                               AS bills,
       round(100.0 * count(*) FILTER (WHERE payment_band = 'nothing paid')           / count(*), 1) AS pct_nothing,
       round(100.0 * count(*) FILTER (WHERE payment_band = 'part paid')              / count(*), 1) AS pct_part,
       round(100.0 * count(*) FILTER (WHERE payment_band = 'paid in full')           / count(*), 1) AS pct_full,
       round(100.0 * count(*) FILTER (WHERE payment_band = 'paid more than charged') / count(*), 1) AS pct_more
FROM bill_bands
GROUP BY ROLLUP (payer_type, payment_status)
ORDER BY grouping(payer_type), bill_bands.payer_type, grouping(payment_status), bill_bands.payment_status;

-- What: FLD-54 crosstab: median charge per specialty within each visit type.
-- Why:  shows whether specialty moves the charge once visit type is accounted for.
SELECT s.specialty_name,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY b.charge_amount)
           FILTER (WHERE e.visit_type = 'outpatient'))::numeric, 2) AS median_outpatient,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY b.charge_amount)
           FILTER (WHERE e.visit_type = 'emergency'))::numeric, 2)  AS median_emergency,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY b.charge_amount)
           FILTER (WHERE e.visit_type = 'inpatient'))::numeric, 2)  AS median_inpatient
FROM billing b
JOIN encounters e  ON e.encounter_id = b.encounter_id
JOIN specialties s ON s.specialty_id = e.specialty_id
WHERE b.charge_amount > 0
GROUP BY s.specialty_name
ORDER BY s.specialty_name;
