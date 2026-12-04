-- =====================================================================================
-- File:    findings/readmission/readmission_checks.sql
-- Purpose: Evidence for every hole in the readmission definition "a discharge followed by a new
--          encounter for the same patient within 30 days" (RDM-01 to RDM-18), overall and by specialty,
--          plus the naive rates and how the rate moves as each hole is closed.
-- Access:  Read-only against clinical. Creates only temporary views and tables (session-only, outside
--          the clinical schema), which vanish when the psql session ends; nothing in the database is
--          changed. Temporary tables hold the visit flags so they are computed once, not per query.
-- Run:     ./scripts/psql.sh findings/readmission/readmission_checks.sql
-- Output:  findings/output/readmission_checks.txt (feeds readmission_findings.md and README.md)
-- Rules:   Index visit = a closed visit (has a discharge date). Its "next visit" = the same patient's
--          next visit by admission date (then ID). Naive readmission = next visit admitted 0 to 30 days
--          after the index discharge (the reading behind the inpatient rate in RDM-02; other readings
--          are compared in RDM-03).
--          "Last 30 days" = discharges after 2026-08-01 (the data ends 2026-08-31).
--          Duplicate visit copy, empty visit and duplicate patient as in ENC-11, REL-03 and PAT-01.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: maps each duplicate patient copy (PAT-01: same cleaned name, DOB, ISO sex, city, region,
--       registration date as a lower ID) to its original ID; every other patient maps to itself.
-- Why:  RDM-16 re-runs the rate with one ID per person, to show readmissions hidden by duplicates.
CREATE TEMP VIEW patient_master AS
SELECT patient_id,
       first_value(patient_id) OVER (
           PARTITION BY lower(trim(first_name)), lower(trim(last_name)), date_of_birth,
                        CASE WHEN sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                             WHEN sex IN ('F', 'f', 'Female', '2') THEN 'F'
                             ELSE 'Unknown' END,
                        city, region, registered_at
           ORDER BY patient_id) AS master_id
FROM patients;

-- What: every visit with yes/no flags: empty (no diagnosis, procedure or bill), duplicate copy, and
--       admitted after the patient's first 'expired' discharge; plus the patient's original ID.
-- Why:  the hole counts and the waterfall test these flags on index and return visits.
CREATE TEMP TABLE visit_flags AS
WITH
-- What: the distinct visits that have a diagnosis, a procedure, a bill (each table read once).
-- Why:  fast way to mark empty visits (a lookup per visit would rescan the unindexed child tables).
documented AS (
    SELECT encounter_id FROM diagnoses
    UNION SELECT encounter_id FROM procedures
    UNION SELECT encounter_id FROM billing
),
-- What: each patient's date of death: their earliest discharge from a visit that ended 'expired'.
-- Why:  a visit admitted after it is impossible (ENC-12).
death AS (
    SELECT patient_id, min(discharge_date) AS death_date
    FROM encounters WHERE discharge_disposition = 'expired'
    GROUP BY patient_id
)
SELECT e.*,
       coalesce(pm.master_id, e.patient_id)                                AS master_patient_id,
       d.encounter_id IS NULL                                              AS is_empty,
       row_number() OVER (PARTITION BY e.patient_id, e.provider_id, e.admission_date, e.visit_type
                          ORDER BY e.encounter_id) > 1                     AS is_duplicate_copy,
       coalesce(e.admission_date > dt.death_date, false)                   AS after_death
FROM encounters e
LEFT JOIN documented d      ON d.encounter_id  = e.encounter_id
LEFT JOIN patient_master pm ON pm.patient_id   = e.patient_id
LEFT JOIN death dt          ON dt.patient_id   = e.patient_id;

-- What: every visit next to the same patient's next visit (by admission date, then ID): its admission
--       date, type, specialty and flags, and the gap in days from this discharge to that admission.
--       "lead" = the value from the next row. Also the same "next visit" with duplicates merged.
-- Why:  a readmission is judged on this pair (index visit -> next visit).
CREATE TEMP VIEW visit_pairs AS
SELECT v.*,
       s.specialty_name,
       lead(v.encounter_id)      OVER w AS next_encounter_id,
       lead(v.admission_date)    OVER w AS next_admission,
       lead(v.visit_type)        OVER w AS next_visit_type,
       lead(v.specialty_id)      OVER w AS next_specialty_id,
       lead(v.is_empty)          OVER w AS next_is_empty,
       lead(v.is_duplicate_copy) OVER w AS next_is_duplicate_copy,
       lead(v.after_death)       OVER w AS next_after_death,
       lead(v.admission_date)    OVER w - v.discharge_date AS gap_days,
       lead(v.admission_date)    OVER m - v.discharge_date AS gap_days_merged
FROM visit_flags v
JOIN specialties s ON s.specialty_id = v.specialty_id
WINDOW w AS (PARTITION BY v.patient_id        ORDER BY v.admission_date, v.encounter_id),
       m AS (PARTITION BY v.master_patient_id ORDER BY v.admission_date, v.encounter_id);

-- What: for each closed visit, whether ANY other visit of the same patient starts 1-30 or 0-30 days
--       after its discharge (a self-join on patient, then one yes/no per visit).
-- Why:  the two alternative readings of the wording compared in RDM-03. A join is used because a
--       lookup per visit would rescan the unindexed encounters table 138,000 times.
CREATE TEMP TABLE any_later_visit AS
SELECT i.encounter_id,
       bool_or(n.admission_date >  i.discharge_date AND n.admission_date <= i.discharge_date + 30) AS any_1_30,
       bool_or(n.admission_date >= i.discharge_date AND n.admission_date <= i.discharge_date + 30) AS any_0_30
FROM encounters i
JOIN encounters n ON n.patient_id = i.patient_id AND n.encounter_id <> i.encounter_id
WHERE i.discharge_date IS NOT NULL
GROUP BY i.encounter_id;

-- What: the index visits (closed visits) with the naive readmission flag and the alternative readings.
-- Why:  every check below counts within these.
CREATE TEMP TABLE index_visits AS
SELECT p.*,
       coalesce(p.gap_days BETWEEN 0 AND 30, false)        AS readmitted,
       coalesce(p.gap_days_merged BETWEEN 0 AND 30, false) AS readmitted_merged,
       coalesce(a.any_1_30, false)                         AS readmitted_any_1_30,
       coalesce(a.any_0_30, false)                         AS readmitted_any_0_30,
       p.discharge_date > (SELECT max(admission_date) - 30 FROM encounters) AS in_last_30_days
FROM visit_pairs p
LEFT JOIN any_later_visit a ON a.encounter_id = p.encounter_id
WHERE p.discharge_date IS NOT NULL;

-- -------------------------------------------------------------------------------------
-- Result 1: the holes, one summary row each
-- -------------------------------------------------------------------------------------

-- What: counts every hole in the definition (and the naive readmissions themselves).
-- Why:  "a hole with a count is a finding"; the README explains each one with these numbers.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts index visits followed by a next visit within 0-30 days (the naive readmissions).
    -- Why:  the literal definition, before closing any hole.
    SELECT 'RDM-01' AS check_id,
           'Naive readmissions: closed visits whose next visit starts 0-30 days after discharge' AS check_description,
           count(*) FILTER (WHERE readmitted) AS rows_found
    FROM index_visits

    UNION ALL
    -- What: the same, counting inpatient index stays only.
    -- Why:  penalty schemes usually judge inpatient stays; the brief doesn't say.
    SELECT 'RDM-02', 'Naive readmissions with inpatient index stays only',
           count(*) FILTER (WHERE readmitted AND visit_type = 'inpatient')
    FROM index_visits

    UNION ALL
    -- What: counts index visits readmitted under the widest reading of the wording (any later visit 0-30 days)
    --       but not under the narrowest (any later visit 1-30); the detail compares all three readings.
    -- Why:  the wording itself is ambiguous: is a same-day return a readmission? must it be the next visit?
    SELECT 'RDM-03', 'Index visits readmitted under the widest reading (any visit 0-30 days) but not the narrowest (any visit 1-30)',
           count(*) FILTER (WHERE readmitted_any_0_30 AND NOT readmitted_any_1_30)
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose index visit ended 'planned_readmission'.
    -- Why:  a planned return isn't a failure of care; penalty schemes exclude it.
    SELECT 'RDM-04', 'Naive readmissions after a planned_readmission discharge',
           count(*) FILTER (WHERE readmitted AND discharge_disposition = 'planned_readmission')
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose index visit ended 'expired' (the patient died).
    -- Why:  a dead patient can't be readmitted; these prove 'expired' or the later visit is wrong.
    SELECT 'RDM-05', 'Naive readmissions after an expired (death) discharge',
           count(*) FILTER (WHERE readmitted AND discharge_disposition = 'expired')
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose return visit is after the patient's recorded death.
    -- Why:  these returns are impossible (ENC-12) yet count as readmissions.
    SELECT 'RDM-06', 'Naive readmissions whose return visit is after the patient''s recorded death',
           count(*) FILTER (WHERE readmitted AND next_after_death)
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose index visit ended 'transferred' and whose next visit starts
    --       the same or the next day.
    -- Why:  a transfer and the stay it leads to are one continuous episode, not a readmission.
    SELECT 'RDM-07', 'Naive readmissions after a transferred discharge, next visit within 0-1 day',
           count(*) FILTER (WHERE readmitted AND discharge_disposition = 'transferred' AND gap_days <= 1)
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose index visit was an outpatient visit.
    -- Why:  under the literal wording a clinic check-up "discharge" can start the clock.
    SELECT 'RDM-08', 'Naive readmissions with an outpatient index visit',
           count(*) FILTER (WHERE readmitted AND visit_type = 'outpatient')
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose return visit is an outpatient visit.
    -- Why:  a follow-up appointment counts as a "readmission" under the literal wording.
    SELECT 'RDM-09', 'Naive readmissions where the return visit is outpatient',
           count(*) FILTER (WHERE readmitted AND next_visit_type = 'outpatient')
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions with a 0-day gap (return admitted on the discharge day).
    -- Why:  same-day returns are often the same episode, a transfer, or a duplicate.
    SELECT 'RDM-10', 'Naive readmissions with a 0-day gap (return on the discharge day)',
           count(*) FILTER (WHERE readmitted AND gap_days = 0)
    FROM index_visits

    UNION ALL
    -- What: counts index visits whose next visit starts BEFORE the discharge (overlapping stays).
    -- Why:  a negative gap falls outside 0-30 and silently drops out; is it a readmission or an error?
    SELECT 'RDM-11', 'Index visits whose next visit starts before the discharge (overlap; not counted)',
           count(*) FILTER (WHERE gap_days < 0)
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose return visit is a duplicate copy (ENC-11).
    -- Why:  a copied visit looks like a same-day readmission.
    SELECT 'RDM-12', 'Naive readmissions where the return visit is a duplicate copy',
           count(*) FILTER (WHERE readmitted AND next_is_duplicate_copy)
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions where the return visit's specialty differs from the index visit's.
    -- Why:  "which specialty keeps readmitting" depends on whether the discharging or readmitting
    --       specialty is blamed.
    SELECT 'RDM-13', 'Naive readmissions where discharging and readmitting specialty differ',
           count(*) FILTER (WHERE readmitted AND next_specialty_id <> specialty_id)
    FROM index_visits

    UNION ALL
    -- What: counts visits with no discharge date.
    -- Why:  an open stay can't start the 30-day clock at all.
    SELECT 'RDM-14', 'Open visits (no discharge date) that can''t start the clock',
           count(*)
    FROM encounters
    WHERE discharge_date IS NULL

    UNION ALL
    -- What: counts index visits discharged in the last 30 days of the data.
    -- Why:  their 30-day window runs past the end of the extract, so "not readmitted" is unknown.
    SELECT 'RDM-15', 'Index visits discharged in the last 30 days of data (can''t be judged yet)',
           count(*) FILTER (WHERE in_last_30_days)
    FROM index_visits

    UNION ALL
    -- What: counts index visits that become readmissions once duplicate patients are merged (PAT-01).
    -- Why:  a return filed under the copy's ID is invisible as a readmission of the original.
    SELECT 'RDM-16', 'Readmissions hidden by duplicate patients (found only after merging copies)',
           count(*) FILTER (WHERE readmitted_merged AND NOT readmitted)
    FROM index_visits

    UNION ALL
    -- What: counts index visits discharged before they were admitted (ENC-10).
    -- Why:  a wrong discharge date starts the clock on the wrong day.
    SELECT 'RDM-17', 'Index visits with discharge before admission (clock starts on a wrong date)',
           count(*) FILTER (WHERE discharge_date < admission_date)
    FROM index_visits

    UNION ALL
    -- What: counts naive readmissions whose return visit is an empty visit (no diagnosis, procedure, bill).
    -- Why:  a return with no clinical content may not be a real visit.
    SELECT 'RDM-18', 'Naive readmissions where the return visit is empty',
           count(*) FILTER (WHERE readmitted AND next_is_empty)
    FROM index_visits
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Detail
-- -------------------------------------------------------------------------------------

-- What: the naive rate (RDM-01) and the inpatient-only rate (RDM-02).
-- Why:  the two headline numbers quoted in readmission_findings.md (RDM-01, RDM-02).
SELECT 'all closed visits' AS index_visits,
       count(*) AS index_n,
       count(*) FILTER (WHERE readmitted) AS readmitted,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2) AS rate_pct
FROM index_visits
UNION ALL
SELECT 'inpatient index stays only',
       count(*) FILTER (WHERE visit_type = 'inpatient'),
       count(*) FILTER (WHERE readmitted AND visit_type = 'inpatient'),
       round(100.0 * count(*) FILTER (WHERE readmitted AND visit_type = 'inpatient')
             / count(*) FILTER (WHERE visit_type = 'inpatient'), 2)
FROM index_visits;

-- What: RDM-03 detail: the rate under three readings of the wording, all closed visits and inpatient only.
-- Why:  shows the wording alone moves the rate by about a point.
WITH readings AS (
    SELECT encounter_id, visit_type,
           readmitted          AS next_0_30,
           readmitted_any_1_30 AS any_1_30,
           readmitted_any_0_30 AS any_0_30
    FROM index_visits
)
SELECT 'next visit, 0-30 days (baseline)' AS reading,
       round(100.0 * avg(next_0_30::int), 2) AS rate_all_closed,
       round(100.0 * avg(next_0_30::int) FILTER (WHERE visit_type = 'inpatient'), 2) AS rate_inpatient
FROM readings
UNION ALL
SELECT 'any later visit, 1-30 days', round(100.0 * avg(any_1_30::int), 2),
       round(100.0 * avg(any_1_30::int) FILTER (WHERE visit_type = 'inpatient'), 2) FROM readings
UNION ALL
SELECT 'any later visit, 0-30 days', round(100.0 * avg(any_0_30::int), 2),
       round(100.0 * avg(any_0_30::int) FILTER (WHERE visit_type = 'inpatient'), 2) FROM readings;

-- What: the holes by specialty of the index (discharging) visit: index visits, naive readmissions and
--       rate, and how many readmissions fall in each hole.
-- Why:  the brief asks "which specialties keep readmitting"; shows whether any hole hits one specialty
--       more than others.
SELECT specialty_name,
       count(*)                                                                     AS index_visits,
       count(*) FILTER (WHERE readmitted)                                           AS readmitted,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 1)              AS naive_rate_pct,
       round(100.0 * count(*) FILTER (WHERE readmitted AND visit_type = 'inpatient')
             / nullif(count(*) FILTER (WHERE visit_type = 'inpatient'), 0), 1)      AS inpatient_rate_pct,
       count(*) FILTER (WHERE readmitted AND discharge_disposition = 'planned_readmission') AS rdm04_planned,
       count(*) FILTER (WHERE readmitted AND discharge_disposition = 'expired')     AS rdm05_after_death_discharge,
       count(*) FILTER (WHERE readmitted AND next_after_death)                      AS rdm06_return_after_death,
       count(*) FILTER (WHERE readmitted AND discharge_disposition = 'transferred' AND gap_days <= 1) AS rdm07_transfer,
       count(*) FILTER (WHERE readmitted AND visit_type = 'outpatient')             AS rdm08_outpatient_index,
       count(*) FILTER (WHERE readmitted AND gap_days = 0)                          AS rdm10_same_day,
       count(*) FILTER (WHERE readmitted AND next_specialty_id <> specialty_id)     AS rdm13_other_specialty,
       count(*) FILTER (WHERE in_last_30_days)                                      AS rdm15_last_30_days
FROM index_visits
GROUP BY specialty_name
ORDER BY naive_rate_pct DESC;

-- What: RDM-13 detail: the readmission rate per specialty, blaming the discharging specialty vs the
--       readmitting specialty.
-- Why:  shows whether the ranking of specialties changes with the choice.
WITH discharging AS (
    -- What: per specialty of the discharge, index visits and readmissions.
    -- Why:  the rate when the discharging specialty is blamed.
    SELECT specialty_id, count(*) AS index_n, count(*) FILTER (WHERE readmitted) AS readmissions
    FROM index_visits GROUP BY specialty_id
),
readmitting AS (
    -- What: per specialty of the return visit, the readmissions it receives.
    -- Why:  the rate when the readmitting specialty is blamed.
    SELECT next_specialty_id AS specialty_id, count(*) AS readmissions
    FROM index_visits WHERE readmitted GROUP BY next_specialty_id
)
SELECT s.specialty_name,
       d.readmissions                                       AS blamed_on_discharging,
       r.readmissions                                       AS blamed_on_readmitting,
       round(100.0 * d.readmissions / d.index_n, 1)         AS rate_discharging_pct,
       round(100.0 * r.readmissions / d.index_n, 1)         AS rate_readmitting_pct
FROM specialties s
JOIN discharging d ON d.specialty_id = s.specialty_id
JOIN readmitting r ON r.specialty_id = s.specialty_id
ORDER BY rate_discharging_pct DESC;

-- What: the waterfall: the readmission rate after closing each hole in turn (cumulative).
-- Why:  shows how far the naive rate is from a defensible one, and which holes matter most.
WITH steps AS (
    SELECT i.*,
           visit_type = 'inpatient'                                                    AS s1_inpatient,
           NOT in_last_30_days                                                         AS s2_judgeable,
           NOT is_empty AND NOT is_duplicate_copy                                      AS s3_real_index,
           discharge_date >= admission_date                                            AS s4_valid_dates,
           discharge_disposition NOT IN ('expired') AND NOT after_death                AS s5_alive,
           discharge_disposition <> 'planned_readmission'                              AS s6_unplanned,
           NOT (discharge_disposition = 'transferred' AND coalesce(gap_days, 99) <= 1) AS s7_not_transfer,
           readmitted
               AND NOT coalesce(next_is_empty, false)
               AND NOT coalesce(next_is_duplicate_copy, false)
               AND NOT coalesce(next_after_death, false)                               AS readmitted_real_return,
           readmitted_merged
               AND NOT coalesce(next_is_empty, false)
               AND NOT coalesce(next_is_duplicate_copy, false)
               AND NOT coalesce(next_after_death, false)                               AS readmitted_merged_real
    FROM index_visits i
)
SELECT 0 AS step, 'naive: all closed visits' AS rule,
       count(*) AS index_n, count(*) FILTER (WHERE readmitted) AS readmitted,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2) AS rate_pct
FROM steps
UNION ALL
SELECT 1, '+ inpatient index stays only', count(*), count(*) FILTER (WHERE readmitted),
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2)
FROM steps WHERE s1_inpatient
UNION ALL
SELECT 2, '+ drop discharges in the last 30 days (RDM-15)', count(*), count(*) FILTER (WHERE readmitted),
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable
UNION ALL
SELECT 3, '+ drop empty and duplicate index visits (REL-03, ENC-11)', count(*), count(*) FILTER (WHERE readmitted),
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable AND s3_real_index
UNION ALL
SELECT 4, '+ drop reversed-date index visits (RDM-17)', count(*), count(*) FILTER (WHERE readmitted),
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable AND s3_real_index AND s4_valid_dates
UNION ALL
SELECT 5, '+ drop deaths and visits after death (RDM-05, ENC-12)', count(*), count(*) FILTER (WHERE readmitted),
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable AND s3_real_index AND s4_valid_dates AND s5_alive
UNION ALL
SELECT 6, '+ drop planned readmissions (RDM-04)', count(*), count(*) FILTER (WHERE readmitted),
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable AND s3_real_index AND s4_valid_dates AND s5_alive AND s6_unplanned
UNION ALL
SELECT 7, '+ drop transfers with next visit within 1 day (RDM-07)', count(*), count(*) FILTER (WHERE readmitted),
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable AND s3_real_index AND s4_valid_dates AND s5_alive AND s6_unplanned AND s7_not_transfer
UNION ALL
SELECT 8, '+ return must be a real visit (not empty, copy or after death)', count(*), count(*) FILTER (WHERE readmitted_real_return),
       round(100.0 * count(*) FILTER (WHERE readmitted_real_return) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable AND s3_real_index AND s4_valid_dates AND s5_alive AND s6_unplanned AND s7_not_transfer
UNION ALL
SELECT 9, '+ merge duplicate patients (RDM-16)', count(*), count(*) FILTER (WHERE readmitted_merged_real),
       round(100.0 * count(*) FILTER (WHERE readmitted_merged_real) / count(*), 2)
FROM steps WHERE s1_inpatient AND s2_judgeable AND s3_real_index AND s4_valid_dates AND s5_alive AND s6_unplanned AND s7_not_transfer
ORDER BY step;

-- What: death sensitivity: the fully cleaned inpatient rate (waterfall step 9) next to the same rate with
--       the three death-based rules switched off (expired index, index after death, return after death).
-- Why:  'expired' is unreliable (ENC-24, ENC-21), so ADR 0006 shows the rate with and without trusting it.
WITH cleaned AS (
    SELECT i.*,
           NOT in_last_30_days
               AND NOT is_empty AND NOT is_duplicate_copy
               AND discharge_date >= admission_date
               AND discharge_disposition <> 'planned_readmission'
               AND NOT (discharge_disposition = 'transferred' AND coalesce(gap_days, 99) <= 1) AS kept_no_death_rule,
           discharge_disposition <> 'expired' AND NOT after_death                         AS alive,
           readmitted_merged
               AND NOT coalesce(next_is_empty, false)
               AND NOT coalesce(next_is_duplicate_copy, false)                            AS readmitted_real_any,
           NOT coalesce(next_after_death, false)                                          AS return_before_death
    FROM index_visits i
    WHERE visit_type = 'inpatient'
)
-- What: one row per variant: index visits kept, readmissions, rate.
-- Why:  the gap between the two rows is how much the death rules move the answer.
SELECT 'with death exclusion (step 9)' AS variant,
       count(*) FILTER (WHERE kept_no_death_rule AND alive)                                        AS index_n,
       count(*) FILTER (WHERE kept_no_death_rule AND alive AND readmitted_real_any AND return_before_death) AS readmitted,
       round(100.0 * count(*) FILTER (WHERE kept_no_death_rule AND alive AND readmitted_real_any AND return_before_death)
             / count(*) FILTER (WHERE kept_no_death_rule AND alive), 2)                            AS rate_pct
FROM cleaned
UNION ALL
SELECT 'without death exclusion',
       count(*) FILTER (WHERE kept_no_death_rule),
       count(*) FILTER (WHERE kept_no_death_rule AND readmitted_real_any),
       round(100.0 * count(*) FILTER (WHERE kept_no_death_rule AND readmitted_real_any)
             / count(*) FILTER (WHERE kept_no_death_rule), 2)
FROM cleaned;

-- What: the same death sensitivity by specialty of the index visit: cleaned rate with and without the
--       three death-based rules (same rules as the query above, same CTE repeated so each query stands alone).
-- Why:  ADR 0006 must show whether trusting 'expired' changes which specialties look worst.
WITH cleaned AS (
    SELECT i.*,
           NOT in_last_30_days
               AND NOT is_empty AND NOT is_duplicate_copy
               AND discharge_date >= admission_date
               AND discharge_disposition <> 'planned_readmission'
               AND NOT (discharge_disposition = 'transferred' AND coalesce(gap_days, 99) <= 1) AS kept_no_death_rule,
           discharge_disposition <> 'expired' AND NOT after_death                         AS alive,
           readmitted_merged
               AND NOT coalesce(next_is_empty, false)
               AND NOT coalesce(next_is_duplicate_copy, false)                            AS readmitted_real_any,
           NOT coalesce(next_after_death, false)                                          AS return_before_death
    FROM index_visits i
    WHERE visit_type = 'inpatient'
)
SELECT specialty_name,
       count(*) FILTER (WHERE kept_no_death_rule AND alive)                     AS index_with_death_rule,
       round(100.0 * count(*) FILTER (WHERE kept_no_death_rule AND alive AND readmitted_real_any AND return_before_death)
             / nullif(count(*) FILTER (WHERE kept_no_death_rule AND alive), 0), 1) AS rate_with_death_rule_pct,
       count(*) FILTER (WHERE kept_no_death_rule)                               AS index_without_death_rule,
       round(100.0 * count(*) FILTER (WHERE kept_no_death_rule AND readmitted_real_any)
             / nullif(count(*) FILTER (WHERE kept_no_death_rule), 0), 1)        AS rate_without_death_rule_pct
FROM cleaned
GROUP BY specialty_name
ORDER BY rate_without_death_rule_pct DESC;

-- What: by specialty of the index visit: the naive inpatient rate (step 1) next to the rate after all
--       holes are closed (step 9 of the waterfall).
-- Why:  Q3 asks for the rate by specialty; shows whether the ranking of specialties survives the cleaning.
WITH cleaned AS (
    SELECT i.*,
           readmitted_merged
               AND NOT coalesce(next_is_empty, false)
               AND NOT coalesce(next_is_duplicate_copy, false)
               AND NOT coalesce(next_after_death, false) AS readmitted_clean,
           NOT in_last_30_days
               AND NOT is_empty AND NOT is_duplicate_copy
               AND discharge_date >= admission_date
               AND discharge_disposition NOT IN ('expired', 'planned_readmission') AND NOT after_death
               AND NOT (discharge_disposition = 'transferred' AND coalesce(gap_days, 99) <= 1) AS kept
    FROM index_visits i
    WHERE visit_type = 'inpatient'
)
SELECT specialty_name,
       count(*)                                                                   AS inpatient_index,
       round(100.0 * count(*) FILTER (WHERE readmitted) / count(*), 1)            AS naive_inpatient_rate_pct,
       count(*) FILTER (WHERE kept)                                               AS index_after_cleaning,
       round(100.0 * count(*) FILTER (WHERE kept AND readmitted_clean)
             / nullif(count(*) FILTER (WHERE kept), 0), 1)                        AS cleaned_rate_pct
FROM cleaned
GROUP BY specialty_name
ORDER BY cleaned_rate_pct DESC;
