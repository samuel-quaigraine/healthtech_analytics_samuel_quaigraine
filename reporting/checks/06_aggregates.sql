-- =====================================================================================
-- File:    reporting/checks/06_aggregates.sql
-- Purpose: Verification of the four pre-computed tables (C1-C4, ADR 0003) against the detail they are
--          built from: V-39 to V-43.
-- Access:  Read-only; writes only to the temporary table verify_results.
-- Run:     through reporting/checks/verify_all.sql (needs 00_setup.sql).
-- Design:  ADR 0003 rule 4: every pre-computed table comes with a reconciliation check. These compare with
--          the reporting detail itself (kind 'self'), so they are judged at every scale.
-- =====================================================================================

-- What: adds the five summary checks: each summary's totals equal the same totals computed from the fact
--       and bridges.
-- Why:  a summary that drifts from the detail would give a fast but wrong answer.
INSERT INTO verify_results (check_id, check_description, expected_value, actual, detail, source, kind)
-- What: C1's visits + empty visits = fact rows.
-- Why:  every visit is in exactly one workload cell.
SELECT 'V-39', 'R  C1 workload: visits + empty visits = fact rows',
       (SELECT count(*) FROM reporting.fact_encounter),
       (SELECT sum(encounters + empty_encounters) FROM reporting.agg_monthly_workload), '', 'ADR 0003 C1', 'self'
UNION ALL
-- What: C2's visits together, summed over all pairs = rows of the bridge join (one per visit and pair).
-- Why:  every diagnosis-procedure pair on every visit is counted once.
SELECT 'V-40', 'R  C2 pairs: visits together = diagnosis x procedure links',
       (SELECT count(*) FROM reporting.bridge_encounter_diagnosis bd
          JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_id = bd.encounter_id),
       (SELECT sum(visits_together) FROM reporting.agg_condition_treatment_pairs), '', 'ADR 0003 C2', 'self'
UNION ALL
-- What: C3's rows = closed, documented inpatient and emergency visits in the fact.
-- Why:  every possible index stay is in C3, once.
SELECT 'V-41', 'R  C3 readmission stays = closed documented inpatient/emergency visits',
       (SELECT count(*) FROM reporting.fact_encounter
         WHERE visit_type IN ('inpatient', 'emergency') AND discharge_date IS NOT NULL AND NOT is_empty_visit),
       (SELECT count(*) FROM reporting.readmission_index_stay), '', 'ADR 0003 C3', 'self'
UNION ALL
-- What: C4's charged and collected = the fact's, in hundredths (whole numbers compare exactly).
-- Why:  Q4's money must match the detail to the cent (and, through V-37 / V-38, clinical.billing).
SELECT 'V-42', 'R  C4 revenue: charged = fact charged (x 100)',
       (SELECT round(sum(charged_amount) * 100) FROM reporting.fact_encounter),
       (SELECT round(sum(charged) * 100) FROM reporting.agg_monthly_revenue), '', 'ADR 0003 C4', 'self'
UNION ALL
-- What: compares money collected in C4 with the fact table, in cents.
-- Why:  Q4's collected column must match the detail to the cent.
SELECT 'V-43', 'R  C4 revenue: collected = fact collected (x 100)',
       (SELECT round(sum(collected_amount) * 100) FROM reporting.fact_encounter),
       (SELECT round(sum(collected) * 100) FROM reporting.agg_monthly_revenue), '', 'ADR 0003 C4', 'self';
