-- =====================================================================================
-- File:    findings/billing/billing_checks.sql
-- Purpose: Data quality checks BIL-01 to BIL-15 on clinical.billing.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/billing/billing_checks.sql
-- Output:  findings/output/billing_checks.txt (feeds billing_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table, one row per check, copied into billing_findings.md.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts extra copies of bills identical apart from billing_id.
    -- Why:  a copied bill counts the same money twice in Q4.
    SELECT 'BIL-01' AS check_id,
           'Exact duplicate bills (identical apart from billing_id), extra rows' AS check_description,
           count(*) - count(DISTINCT (encounter_id, charge_amount, payer_type, billed_at,
                                      paid_amount, payment_status)) AS rows_found
    FROM billing

    UNION ALL
    -- What: counts visits that carry two or more DIFFERENT bills (copies don't count).
    -- Why:  the extract has about one bill per visit; a second, different bill needs explaining for Q4.
    SELECT 'BIL-02',
           'Visit with two or more different bills (visits)',
           count(*)
    FROM (SELECT encounter_id
          FROM (SELECT DISTINCT encounter_id, charge_amount, payer_type, billed_at,
                                paid_amount, payment_status FROM billing) d
          GROUP BY encounter_id HAVING count(*) > 1) AS x

    UNION ALL
    -- What: counts bills whose visit doesn't exist (anti-join: rows with no match in the other table).
    -- Why:  an orphan bill has no specialty or visit month, so Q4 can't place its money.
    SELECT 'BIL-03',
           'encounter_id not in encounters (orphan bills)',
           count(*)
    FROM billing b
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id)

    UNION ALL
    -- What: counts bills with a negative charge.
    -- Why:  a negative charge subtracts revenue in Q4; it needs to be a real refund to be kept as is.
    SELECT 'BIL-04',
           'Negative charge_amount',
           count(*)
    FROM billing
    WHERE charge_amount < 0

    UNION ALL
    -- What: counts bills (with a positive charge) where more was paid than was charged.
    -- Why:  overpayment is possible but rare; if common it questions one of the two amounts.
    --       Negative charges are left out: any payment is "more" than a negative charge (see BIL-04).
    SELECT 'BIL-05',
           'Paid more than charged (positive charges only)',
           count(*)
    FROM billing
    WHERE charge_amount >= 0 AND paid_amount > charge_amount

    UNION ALL
    -- What: counts bills marked 'paid' where less than the charge was paid.
    -- Why:  the status says settled, the amount says not; one of the two is wrong.
    SELECT 'BIL-06',
           'Status ''paid'' but paid_amount < charge_amount',
           count(*)
    FROM billing
    WHERE payment_status = 'paid' AND paid_amount < charge_amount

    UNION ALL
    -- What: counts bills marked 'outstanding' where some money was received.
    -- Why:  the status says nothing received, the amount says otherwise.
    SELECT 'BIL-07',
           'Status ''outstanding'' but paid_amount > 0',
           count(*)
    FROM billing
    WHERE payment_status = 'outstanding' AND paid_amount > 0

    UNION ALL
    -- What: counts bills marked 'partially_paid' where nothing, or the full charge, was paid.
    -- Why:  "partial" can't be zero or complete.
    SELECT 'BIL-08',
           'Status ''partially_paid'' but paid_amount = 0 or >= charge_amount',
           count(*)
    FROM billing
    WHERE payment_status = 'partially_paid' AND (paid_amount = 0 OR paid_amount >= charge_amount)

    UNION ALL
    -- What: counts bills marked 'written_off' where the full charge was paid.
    -- Why:  a fully paid bill wasn't written off.
    SELECT 'BIL-09',
           'Status ''written_off'' but paid_amount >= charge_amount',
           count(*)
    FROM billing
    WHERE payment_status = 'written_off' AND paid_amount >= charge_amount

    UNION ALL
    -- What: counts bills with any of the status contradictions BIL-06 to BIL-09.
    -- Why:  the overall size of the problem: if large, Q4 must use amounts and ignore the status.
    SELECT 'BIL-10',
           'Status contradicts the amounts (any of BIL-06 to BIL-09)',
           count(*)
    FROM billing
    WHERE (payment_status = 'paid'           AND paid_amount < charge_amount)
       OR (payment_status = 'outstanding'    AND paid_amount > 0)
       OR (payment_status = 'partially_paid' AND (paid_amount = 0 OR paid_amount >= charge_amount))
       OR (payment_status = 'written_off'    AND paid_amount >= charge_amount)

    UNION ALL
    -- What: counts bills whose date differs from their visit's admission date.
    -- Why:  if 0, revenue by bill month and by visit month are the same thing in Q4.
    SELECT 'BIL-11',
           'billed_at differs from the visit''s admission date',
           count(*)
    FROM billing b
    JOIN encounters e ON e.encounter_id = b.encounter_id
    WHERE b.billed_at <> e.admission_date

    UNION ALL
    -- What: counts visits with no bill (anti-join from encounters).
    -- Why:  a visit with no bill brings no revenue into Q4; the relationships topic asks why.
    SELECT 'BIL-12',
           'Visits with no bill',
           count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM billing b WHERE b.encounter_id = e.encounter_id)

    UNION ALL
    -- What: counts bills missing an amount, payer, date or status.
    -- Why:  a bill missing any of these can't be used in Q4.
    SELECT 'BIL-13',
           'charge, paid, payer_type, billed_at or payment_status missing or blank',
           count(*)
    FROM billing
    WHERE charge_amount IS NULL OR paid_amount IS NULL OR billed_at IS NULL
       OR coalesce(trim(payer_type), '') = '' OR coalesce(trim(payment_status), '') = ''

    UNION ALL
    -- What: counts bills with a negative paid amount.
    -- Why:  a negative payment would be a refund recorded in the wrong column.
    SELECT 'BIL-14',
           'Negative paid_amount',
           count(*)
    FROM billing
    WHERE paid_amount < 0

    UNION ALL
    -- What: counts bills with a payer type or status outside the known lists.
    -- Why:  unexpected values would be dropped or mislabelled by Q4.
    SELECT 'BIL-15',
           'payer_type or payment_status not in the known list',
           count(*)
    FROM billing
    WHERE payer_type NOT IN ('NHIS', 'private_insurance', 'self_pay', 'corporate')
       OR payment_status NOT IN ('paid', 'partially_paid', 'outstanding', 'written_off')
) AS summary
ORDER BY check_id;

-- What: where the duplicate copies sit: their billing ID range, and whether their visit exists.
-- Why:  explains BIL-01: shows whether the copies are the last bill IDs, an appended block.
SELECT count(*)                                                                  AS duplicate_copies,
       min(billing_id)                                                           AS first_copy_id,
       max(billing_id)                                                           AS last_copy_id,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM encounters e
                                      WHERE e.encounter_id = x.encounter_id))   AS copies_with_real_visit
FROM (SELECT b.*,
             row_number() OVER (PARTITION BY encounter_id, charge_amount, payer_type, billed_at,
                                             paid_amount, payment_status
                                ORDER BY billing_id) AS copy_number
      FROM billing b) x
WHERE copy_number > 1;

-- What: the bills of the visit(s) with two different bills.
-- Why:  explains BIL-02 row by row.
SELECT encounter_id, billing_id, charge_amount, payer_type, billed_at, paid_amount, payment_status
FROM billing
WHERE encounter_id IN (SELECT encounter_id
                       FROM (SELECT DISTINCT encounter_id, charge_amount, payer_type, billed_at,
                                             paid_amount, payment_status FROM billing) d
                       GROUP BY encounter_id HAVING count(*) > 1)
ORDER BY encounter_id, billing_id;

-- What: orphan bills (BIL-03): rows, distinct visit IDs, the ID range, and the money involved.
-- Why:  explains BIL-03: shows whether they sit in their own ID range, far above real visit IDs.
SELECT count(*)                      AS orphan_bills,
       count(DISTINCT encounter_id)  AS distinct_visit_ids,
       min(encounter_id)             AS lowest_id,
       max(encounter_id)             AS highest_id,
       sum(charge_amount)            AS total_charged,
       sum(paid_amount)              AS total_paid
FROM billing b
WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id);

-- What: negative charges (BIL-04): how many were paid, whether their visit has another bill, and
--       their size without the minus sign by visit type.
-- Why:  tests "flipped sign, not refund": a refund would sit next to an original bill; a flipped
--       sign stands alone and has the normal size for its visit type.
SELECT e.visit_type,
       count(*)                                                     AS negative_bills,
       count(*) FILTER (WHERE b.paid_amount > 0)                    AS with_payment,
       count(*) FILTER (WHERE b.paid_amount > abs(b.charge_amount)) AS paid_more_than_abs_charge,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM billing o
                                      WHERE o.encounter_id = b.encounter_id
                                        AND o.billing_id <> b.billing_id)) AS visit_has_another_bill,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY abs(b.charge_amount))  AS median_abs_charge
FROM billing b
JOIN encounters e ON e.encounter_id = b.encounter_id
WHERE b.charge_amount < 0
GROUP BY e.visit_type
ORDER BY e.visit_type;

-- What: the median positive charge by visit type, to compare with the line above.
-- Why:  if the negative charges' size matches, they are ordinary bills with the sign flipped.
SELECT e.visit_type,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY b.charge_amount)::numeric, 2) AS median_positive_charge
FROM billing b
JOIN encounters e ON e.encounter_id = b.encounter_id
WHERE b.charge_amount > 0
GROUP BY e.visit_type
ORDER BY e.visit_type;

-- What: "paid more than charged" counted with and without the negative charges.
-- Why:  the first count includes every negative charge (BIL-04); the second leaves them out.
SELECT count(*) FILTER (WHERE paid_amount > charge_amount)                         AS all_bills,
       count(*) FILTER (WHERE paid_amount > charge_amount AND charge_amount >= 0)  AS positive_charges_only,
       count(*) FILTER (WHERE paid_amount > charge_amount AND charge_amount < 0)   AS negative_charges
FROM billing;

-- What: payment status against the amount actually paid: none, part, in full, or more.
-- Why:  explains BIL-06 to BIL-10: shows how little the status tells about the money.
SELECT payment_status,
       count(*) FILTER (WHERE paid_amount = 0)                                        AS paid_nothing,
       count(*) FILTER (WHERE paid_amount > 0 AND paid_amount < charge_amount)        AS paid_part,
       count(*) FILTER (WHERE paid_amount = charge_amount AND charge_amount > 0)      AS paid_exactly,
       count(*) FILTER (WHERE paid_amount > charge_amount)                            AS paid_more,
       count(*)                                                                       AS bills
FROM billing
GROUP BY payment_status
ORDER BY payment_status;
