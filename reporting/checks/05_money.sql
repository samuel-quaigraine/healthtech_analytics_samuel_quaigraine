-- =====================================================================================
-- File:    reporting/checks/05_money.sql
-- Purpose: Verification of the revenue measures: V-33 to V-38.
-- Access:  Read-only; writes only to temporary tables.
-- Run:     through reporting/checks/verify_all.sql (needs 00_setup.sql).
-- Design:  ADR 0001 (charged and collected, never payment_status); R-24..R-26; BIL-01, BIL-03, BIL-04.
-- =====================================================================================

-- What: the money in clinical.billing, the part the quality log explains (excluded bills, corrected
--       signs), and the totals in the fact (temporary table, one row).
-- Why:  every unit of money billed or collected must be on a fact row or in the log.
CREATE TEMP TABLE verify_money AS
WITH
-- What: the bills excluded by R-24 (copies) or R-25 (no such visit), each once.
-- Why:  their money is deliberately not on any fact row.
excluded_bills AS (
    SELECT DISTINCT source_id AS billing_id
    FROM reporting.quality_log WHERE rule_id IN ('R-24', 'R-25')
)
SELECT (SELECT sum(charge_amount) FROM clinical.billing)                                        AS raw_charged,
       (SELECT sum(paid_amount)   FROM clinical.billing)                                        AS raw_collected,
       (SELECT sum(b.charge_amount) FROM clinical.billing b JOIN excluded_bills USING (billing_id)) AS excluded_charged,
       (SELECT sum(b.paid_amount)   FROM clinical.billing b JOIN excluded_bills USING (billing_id)) AS excluded_collected,
       (SELECT coalesce(sum(b.charge_amount), 0) FROM clinical.billing b
         WHERE b.charge_amount < 0
           AND b.billing_id NOT IN (SELECT billing_id FROM excluded_bills))                     AS negative_kept,
       (SELECT sum(charged_amount)   FROM reporting.fact_encounter)                             AS fact_charged,
       (SELECT sum(collected_amount) FROM reporting.fact_encounter)                             AS fact_collected,
       (SELECT sum(b.charge_amount) FROM clinical.billing b
         WHERE b.billing_id IN (SELECT source_id FROM reporting.quality_log WHERE rule_id = 'R-25')) AS orphan_charged;

-- What: adds the money checks: excluded and corrected bills, and charged and collected reconciled to the
--       cent (amounts x 100, so they compare as whole numbers).
-- Why:  Q4's totals must match clinical exactly once each rule is accounted for.
INSERT INTO verify_results (check_id, check_description, expected_value, actual, detail, source, kind)
-- What: bills excluded or corrected, from the quality log.
-- Why:  R-24, R-25, R-26.
SELECT 'V-33', 'Duplicate bills excluded (logged)', 420,
       (SELECT count(*) FROM reporting.quality_log WHERE rule_id = 'R-24'), '', 'BIL-01', 'scaled'
UNION ALL
-- What: counts bills for visits that don't exist, from the quality log.
-- Why:  the orphan bills of BIL-03, logged rather than silently dropped.
SELECT 'V-34', 'Bills for visits that don''t exist excluded (logged)', 311,
       (SELECT count(*) FROM reporting.quality_log WHERE rule_id = 'R-25'), '', 'BIL-03', 'scaled'
UNION ALL
-- What: sums the charges on those orphan bills, in cents.
-- Why:  shows how much money the excluded orphan bills carry (BIL-03).
SELECT 'V-35', 'Charged on bills for visits that don''t exist (x 100)', 63617756,
       round(orphan_charged * 100), 'at 1x: 636,177.56', 'BIL-03', 'scaled'
FROM verify_money
UNION ALL
-- What: counts negative charges whose sign was corrected, from the quality log.
-- Why:  the negative charges of BIL-04, each logged.
SELECT 'V-36', 'Negative charges sign-corrected (logged)', 141,
       (SELECT count(*) FROM reporting.quality_log WHERE rule_id = 'R-26'), '', 'BIL-04', 'scaled'
UNION ALL
-- What: charged in clinical = fact + excluded bills - sign corrections; collected = fact + excluded.
-- Why:  every unit of money is on a fact row or explained by the log.
SELECT 'V-37', 'R  charged: clinical = fact + excluded - sign fixes (x 100)',
       round(raw_charged * 100), round((fact_charged + excluded_charged + 2 * negative_kept) * 100),
       'fact ' || fact_charged || ', excluded ' || excluded_charged || ', sign fixes ' || (-2 * negative_kept),
       'BIL-01, BIL-03, BIL-04', 'self'
FROM verify_money
UNION ALL
-- What: compares money collected in clinical with the fact plus the excluded bills, in cents.
-- Why:  every unit collected is on a fact row or explained by the log.
SELECT 'V-38', 'R  collected: clinical = fact + excluded (x 100)',
       round(raw_collected * 100), round((fact_collected + excluded_collected) * 100),
       'fact ' || fact_collected || ', excluded ' || excluded_collected, 'BIL-01, BIL-03', 'self'
FROM verify_money;
