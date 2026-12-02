-- =====================================================================================
-- File:    findings/billing/billing_profile.sql
-- Purpose: Describe every column of clinical.billing (nulls, distinct values, range,
--          most common value) and break down payer, status and charges by visit type.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/billing/billing_profile.sql
-- Output:  findings/output/billing_profile.txt (feeds findings/billing/README.md)
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "billing" instead of "clinical.billing".
SET search_path TO clinical, public;

-- What: one result row per column: data type, row count, blanks, distinct values, repeats,
--       smallest and largest value, and the most frequent value with how often it occurs.
-- Why:  the column table in README.md is built from this output, never typed from memory.
--       "repeated_rows" = filled-in rows that reuse a value already seen (filled rows minus distinct values);
--       "most_common" ties are broken by the smallest value.
--
-- What: profile of billing_id, the bill's identifier.
-- Why:  confirms every bill has its own ID; copies (BIL-01) differ only in this column.
SELECT 'billing_id'                                    AS column_name,
       pg_typeof(min(billing_id))::text                AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(billing_id)                    AS null_rows,
       count(DISTINCT billing_id)                      AS distinct_values,
       count(billing_id) - count(DISTINCT billing_id)  AS repeated_rows,
       min(billing_id)::text                           AS min_value,
       max(billing_id)::text                           AS max_value,
       (SELECT billing_id || ' (' || count(*) || ')' FROM billing
         WHERE billing_id IS NOT NULL GROUP BY billing_id
         ORDER BY count(*) DESC, billing_id LIMIT 1)   AS most_common
FROM billing
UNION ALL
-- What: profile of encounter_id, the visit the bill belongs to.
-- Why:  Q4 takes the specialty and month from the visit; repeats mean visits with more than one bill.
SELECT 'encounter_id',
       pg_typeof(min(encounter_id))::text,
       count(*),
       count(*) - count(encounter_id),
       count(DISTINCT encounter_id),
       count(encounter_id) - count(DISTINCT encounter_id),
       min(encounter_id)::text,
       max(encounter_id)::text,
       (SELECT encounter_id || ' (' || count(*) || ')' FROM billing
         WHERE encounter_id IS NOT NULL GROUP BY encounter_id
         ORDER BY count(*) DESC, encounter_id LIMIT 1)
FROM billing
UNION ALL
-- What: profile of charge_amount, the amount billed.
-- Why:  "revenue" in Q4 if revenue means charged; min exposes negative charges (BIL-04).
SELECT 'charge_amount',
       pg_typeof(min(charge_amount))::text,
       count(*),
       count(*) - count(charge_amount),
       count(DISTINCT charge_amount),
       count(charge_amount) - count(DISTINCT charge_amount),
       min(charge_amount)::text,
       max(charge_amount)::text,
       (SELECT charge_amount || ' (' || count(*) || ')' FROM billing
         WHERE charge_amount IS NOT NULL GROUP BY charge_amount
         ORDER BY count(*) DESC, charge_amount LIMIT 1)
FROM billing
UNION ALL
-- What: profile of payer_type (who pays: NHIS, private insurance, self-pay, corporate).
-- Why:  a natural Q4 breakdown; NHIS = Ghana's National Health Insurance Scheme.
SELECT 'payer_type',
       pg_typeof(min(payer_type))::text,
       count(*),
       count(*) - count(payer_type),
       count(DISTINCT payer_type),
       count(payer_type) - count(DISTINCT payer_type),
       min(payer_type),
       max(payer_type),
       (SELECT payer_type || ' (' || count(*) || ')' FROM billing
         WHERE payer_type IS NOT NULL GROUP BY payer_type
         ORDER BY count(*) DESC, payer_type LIMIT 1)
FROM billing
UNION ALL
-- What: profile of billed_at, the bill date.
-- Why:  if it always equals the admission date, revenue by bill month = revenue by visit month (BIL-11).
SELECT 'billed_at',
       pg_typeof(min(billed_at))::text,
       count(*),
       count(*) - count(billed_at),
       count(DISTINCT billed_at),
       count(billed_at) - count(DISTINCT billed_at),
       min(billed_at)::text,
       max(billed_at)::text,
       (SELECT billed_at || ' (' || count(*) || ')' FROM billing
         WHERE billed_at IS NOT NULL GROUP BY billed_at
         ORDER BY count(*) DESC, billed_at LIMIT 1)
FROM billing
UNION ALL
-- What: profile of paid_amount, the amount actually received.
-- Why:  "revenue" in Q4 if revenue means collected; the evidence of payment, unlike the status.
SELECT 'paid_amount',
       pg_typeof(min(paid_amount))::text,
       count(*),
       count(*) - count(paid_amount),
       count(DISTINCT paid_amount),
       count(paid_amount) - count(DISTINCT paid_amount),
       min(paid_amount)::text,
       max(paid_amount)::text,
       (SELECT paid_amount || ' (' || count(*) || ')' FROM billing
         WHERE paid_amount IS NOT NULL GROUP BY paid_amount
         ORDER BY count(*) DESC, paid_amount LIMIT 1)
FROM billing
UNION ALL
-- What: profile of payment_status (paid, partially_paid, outstanding, written_off).
-- Why:  compared with the amounts in BIL-06 to BIL-10.
SELECT 'payment_status',
       pg_typeof(min(payment_status))::text,
       count(*),
       count(*) - count(payment_status),
       count(DISTINCT payment_status),
       count(payment_status) - count(DISTINCT payment_status),
       min(payment_status),
       max(payment_status),
       (SELECT payment_status || ' (' || count(*) || ')' FROM billing
         WHERE payment_status IS NOT NULL GROUP BY payment_status
         ORDER BY count(*) DESC, payment_status LIMIT 1)
FROM billing;

-- What: counts bills by payer type.
-- Why:  value breakdown (4 values).
SELECT payer_type, count(*) AS bills
FROM billing
GROUP BY payer_type
ORDER BY count(*) DESC;

-- What: counts bills by payment status, with how many of each have nothing paid.
-- Why:  value breakdown (4 values); "nothing paid" previews the status contradictions.
SELECT payment_status,
       count(*)                              AS bills,
       count(*) FILTER (WHERE paid_amount = 0) AS nothing_paid
FROM billing
GROUP BY payment_status
ORDER BY count(*) DESC;

-- What: median, average and total charge and paid amount per visit type (bills with a known visit).
-- Why:  shows charges follow visit type (inpatient far above outpatient): evidence the amounts are real.
SELECT e.visit_type,
       count(*)                                                          AS bills,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY b.charge_amount)      AS median_charge,
       round(avg(b.charge_amount), 2)                                    AS avg_charge,
       sum(b.charge_amount)                                              AS total_charged,
       sum(b.paid_amount)                                                AS total_paid
FROM billing b
JOIN encounters e ON e.encounter_id = b.encounter_id
GROUP BY e.visit_type
ORDER BY e.visit_type;

-- What: overall totals: charged, paid, and the share collected.
-- Why:  the two candidate meanings of "revenue" for Q4, before any cleaning.
SELECT sum(charge_amount)                                  AS total_charged,
       sum(paid_amount)                                    AS total_paid,
       round(100.0 * sum(paid_amount) / sum(charge_amount), 1) AS pct_collected
FROM billing;
