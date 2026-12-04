-- =====================================================================================
-- File:    reporting/checks/01_visits.sql
-- Purpose: Verification of the visits (fact_encounter): V-01 to V-11.
-- Access:  Read-only; writes only to the temporary table verify_results.
-- Run:     through reporting/checks/verify_all.sql (needs 00_setup.sql).
-- Design:  ADR 0001 (grain, flags), R-08..R-16, SPA-10.
-- =====================================================================================

-- What: adds the visit checks: row counts, each flag, and the three flags reconciled with the excluded copies.
-- Why:  every clinical visit must be in the fact or in the log, and each flag must reproduce its finding.
INSERT INTO verify_results (check_id, check_description, expected_value, actual, detail, source, kind)
WITH
-- What: the flag counts in the fact table, computed once.
-- Why:  most checks below read them.
f AS (
    SELECT count(*)                                     AS n,
           count(*) FILTER (WHERE is_empty_visit)       AS empty,
           count(*) FILTER (WHERE is_open)              AS open,
           count(*) FILTER (WHERE dates_reversed)       AS reversed,
           count(*) FILTER (WHERE after_recorded_death) AS after_death,
           count(*) FILTER (WHERE overlaps_previous)    AS overlap_prev,
           count(*) FILTER (WHERE specialty_differs)    AS spec_diff,
           count(*) FILTER (WHERE unknown_patient)      AS unk_patient,
           count(*) FILTER (WHERE unknown_provider)     AS unk_provider
    FROM reporting.fact_encounter
),
-- What: the same flags on the excluded copies.
-- Why:  the second half of each reconciliation.
x AS (
    SELECT count(*)                                     AS n,
           count(*) FILTER (WHERE after_recorded_death) AS after_death,
           count(*) FILTER (WHERE overlaps_previous)    AS overlap_prev,
           count(*) FILTER (WHERE specialty_differs)    AS spec_diff
    FROM excluded_copies
)
-- What: every clinical visit is in the fact or excluded as a copy.
-- Why:  nothing is lost silently (ADR 0001).
SELECT 'V-01', 'R  clinical visits = fact rows + excluded copies',
       (SELECT count(*) FROM clinical.encounters), f.n + x.n,
       'fact ' || f.n || ' + excluded ' || x.n, 'ADR 0001', 'self'
FROM f, x
UNION ALL
-- What: empty duplicate copies left out (R-08), and the fact's row count.
-- Why:  the true copies of ENC-11; the grain sentence of ADR 0001 states the row count.
SELECT 'V-02', 'Empty duplicate copies excluded (R-08)', 261, x.n, '', 'REL-05, ENC-11', 'scaled' FROM x
UNION ALL
-- What: counts the rows in the fact table.
-- Why:  the grain of ADR 0001: one row per visit once the 261 copies are out.
SELECT 'V-03', 'Fact rows', 138427, f.n, '', 'ADR 0001', 'scaled' FROM f
UNION ALL
-- What: the simple flags: empty, open, reversed dates, unknown patient, unknown provider.
-- Why:  R-09, R-14, R-13, R-10, R-11: kept and flagged, not deleted.
SELECT 'V-04', 'Empty visits kept with is_empty_visit', 2545, f.empty, '', 'REL-06', 'scaled' FROM f
UNION ALL
-- What: counts fact rows flagged is_open (no discharge date).
-- Why:  R-14 keeps open visits, flagged, so Q3 can leave them out (ENC-07).
SELECT 'V-05', 'Open visits (is_open)', 565, f.open, '', 'ENC-07', 'scaled' FROM f
UNION ALL
-- What: counts fact rows flagged dates_reversed.
-- Why:  R-13 keeps reversed stays, flagged, so length of stay and Q3 can skip them (ENC-10).
SELECT 'V-06', 'Discharge before admission (dates_reversed)', 180, f.reversed, '', 'ENC-10', 'scaled' FROM f
UNION ALL
-- What: counts fact rows linked to the unknown-patient row (key -1).
-- Why:  R-10 keeps visits of unknown patients instead of dropping them (ENC-01).
SELECT 'V-07', 'Unknown patient (key -1)', 95, f.unk_patient, '', 'ENC-01', 'scaled' FROM f
UNION ALL
-- What: counts fact rows linked to the unknown-provider row (key -1).
-- Why:  R-11 keeps visits of unknown providers instead of dropping them (ENC-02).
SELECT 'V-08', 'Unknown provider (key -1)', 240, f.unk_provider, '', 'ENC-02', 'scaled' FROM f
UNION ALL
-- What: after death, overlaps and specialty changes, each as fact + excluded copies.
-- Why:  reconciles ENC-12, ENC-14 and SPA-10 exactly (the findings counted the copies too).
SELECT 'V-09', 'R  Visits after recorded death (fact + excluded)', 9400, f.after_death + x.after_death,
       'fact ' || f.after_death || ' + excluded ' || x.after_death, 'ENC-12', 'scaled' FROM f, x
UNION ALL
-- What: counts overlapping visits in the fact plus those among the excluded copies.
-- Why:  reconciles ENC-14 exactly: the finding counted the copies too.
SELECT 'V-10', 'R  Overlapping visits (fact + excluded)', 1439, f.overlap_prev + x.overlap_prev,
       'fact ' || f.overlap_prev || ' + excluded ' || x.overlap_prev, 'ENC-14', 'scaled' FROM f, x
UNION ALL
-- What: counts visits whose specialty at the time differs from the raw one, fact plus excluded copies.
-- Why:  reconciles SPA-10 exactly: the finding counted the copies too.
SELECT 'V-11', 'R  Specialty at the time differs from raw (fact + excluded)', 6088, f.spec_diff + x.spec_diff,
       'fact ' || f.spec_diff || ' + excluded ' || x.spec_diff, 'SPA-10', 'scaled' FROM f, x;
