-- =====================================================================================
-- File:    reporting/checks/q3_reconciliation.sql
-- Purpose: Explains, step by step, why Q3 on the reporting layer (21.65% / 20.39% at 1x) differs slightly
--          from the readmission check's RDM-19 (21.60% / 20.35%), so no difference is left unexplained.
-- Access:  Read-only.
-- Run:     DB=healthtech_1x ./scripts/psql.sh reporting/checks/q3_reconciliation.sql > reporting/results/1x/q3_reconciliation.txt
--          (1x only: the first row is the 1x finding RDM-19.)
-- Why the two differ (ADR 0006 rule in both):
--   1. The fact has no empty duplicate copies (R-08). In clinical, a copy sits right after its original,
--      so it was the original's "next visit" and hid the visit after it; without it, that visit counts.
--   2. findings/readmission/readmission_checks.sql measured the gap to the MERGED patient's next visit, but
--      took the transfer gap and the "next visit is empty / after death" flags from the UNMERGED patient's
--      next visit. For merged duplicate patients these can be different visits. Q3 uses the merged next
--      visit for every test.
-- =====================================================================================

-- What: three rows: RDM-19 as published, the readmission check's logic re-run on the fact (difference 1
--       only), and the Q3 rule on the fact (differences 1 and 2).
-- Why:  each row's change from the one above is one of the two causes, so the gap is fully accounted for.
WITH
-- What: every fact visit with its next visit twice: for the merged person (m) and for the raw patient ID (r).
-- Why:  the two ways of choosing "the next visit" that the two calculations used.
pairs AS (
    SELECT f.*,
           lead(f.admission_date)       OVER m - f.discharge_date AS gap_merged,
           lead(f.is_empty_visit)       OVER m                    AS next_empty_merged,
           lead(f.after_recorded_death) OVER m                    AS next_dead_merged,
           lead(f.admission_date)       OVER r - f.discharge_date AS gap_raw,
           lead(f.is_empty_visit)       OVER r                    AS next_empty_raw,
           lead(f.after_recorded_death) OVER r                    AS next_dead_raw
    FROM reporting.fact_encounter f
    WINDOW m AS (PARTITION BY f.patient_key, CASE WHEN f.patient_key = -1 THEN f.source_patient_id END
                 ORDER BY f.admission_date, f.encounter_id),
           r AS (PARTITION BY f.source_patient_id ORDER BY f.admission_date, f.encounter_id)
),
-- What: the inpatient stays that can start the clock, apart from the transfer rule (it depends on which
--       next visit is used, so it is applied per variant below).
-- Why:  the index stays of ADR 0006.
candidates AS (
    SELECT p.*,
           coalesce(p.discharge_disposition, '') <> 'expired' AND NOT p.after_recorded_death AS alive
    FROM pairs p
    WHERE p.visit_type = 'inpatient'
      AND p.discharge_date IS NOT NULL
      AND p.discharge_date <= (SELECT max(admission_date) FROM reporting.fact_encounter) - 30
      AND NOT p.is_empty_visit
      AND coalesce(p.discharge_disposition, '') <> 'planned_readmission'
)
-- What: RDM-19 as published in findings/readmission/README.md (1x).
-- Why:  the starting point.
SELECT 1 AS step, 'RDM-19, findings/readmission (readmission check, clinical data)' AS variant,
       25815 AS index_stays, 5576 AS readmissions, 21.60 AS rate_pct,
       23632 AS index_stays_death_rules, 4810 AS readmissions_death_rules, 20.35 AS rate_death_rules_pct
UNION ALL
-- What: the readmission check's choice of next visit (merged for the gap, raw for flags and transfers),
--       on the fact, which has no empty duplicate copies.
-- Why:  the change from step 1 is cause 1 (copies removed).
SELECT 2, 'same logic on the reporting fact (empty copies removed)',
       count(*) FILTER (WHERE t),
       count(*) FILTER (WHERE t AND r),
       round(100.0 * count(*) FILTER (WHERE t AND r) / count(*) FILTER (WHERE t), 2),
       count(*) FILTER (WHERE t AND alive),
       count(*) FILTER (WHERE t AND alive AND r AND NOT coalesce(next_dead_raw, false)),
       round(100.0 * count(*) FILTER (WHERE t AND alive AND r AND NOT coalesce(next_dead_raw, false))
             / count(*) FILTER (WHERE t AND alive), 2)
FROM (SELECT c.*,
             NOT (coalesce(discharge_disposition, '') = 'transferred' AND coalesce(gap_raw, 99) <= 1) AS t,
             coalesce(gap_merged BETWEEN 0 AND 30, false) AND NOT coalesce(next_empty_raw, false)    AS r
      FROM candidates c) mix
UNION ALL
-- What: the Q3 rule: the merged person's next visit for every test (same as reporting/queries/q3_readmissions.sql).
-- Why:  the change from step 2 is cause 2; this row must equal Q3's "All specialties" row.
SELECT 3, 'Q3 rule (merged next visit for every test) = reporting/queries/q3_readmissions.sql',
       count(*) FILTER (WHERE t),
       count(*) FILTER (WHERE t AND r),
       round(100.0 * count(*) FILTER (WHERE t AND r) / count(*) FILTER (WHERE t), 2),
       count(*) FILTER (WHERE t AND alive),
       count(*) FILTER (WHERE t AND alive AND r AND NOT coalesce(next_dead_merged, false)),
       round(100.0 * count(*) FILTER (WHERE t AND alive AND r AND NOT coalesce(next_dead_merged, false))
             / count(*) FILTER (WHERE t AND alive), 2)
FROM (SELECT c.*,
             NOT (coalesce(discharge_disposition, '') = 'transferred' AND coalesce(gap_merged, 99) <= 1) AS t,
             coalesce(gap_merged BETWEEN 0 AND 30, false) AND NOT coalesce(next_empty_merged, false)    AS r
      FROM candidates c) q3
ORDER BY step;
