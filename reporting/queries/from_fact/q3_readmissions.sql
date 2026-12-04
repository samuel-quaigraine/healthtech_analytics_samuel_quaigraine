-- =====================================================================================
-- File:    reporting/queries/from_fact/q3_readmissions.sql
-- Note:    Straight from the fact table, kept for comparison. The live query reads the pre-computed
--          table instead (reporting/queries/q3_readmissions.sql, ADR 0003); both give identical answers.
-- Purpose: Q3 30-day readmission rate by specialty, by the rule in ADR 0006, with and without the death
--          exclusion, answered from the reporting star schema. Last row: all specialties together.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_4x reporting reporting/queries/from_fact/q3_readmissions.sql q3_from_fact
-- Rules:   (ADR 0006, plain words) A readmission is counted when a patient discharged from an INPATIENT
--          stay comes back for any REAL visit within 0 to 30 days of the discharge. Each stay is judged
--          once, against the patient's NEXT visit (patients merged: PAT-01, RDM-16). Reported under the
--          specialty that discharged the patient, as it was at the time.
--   Index stays (the stays that start the clock) leave out: stays discharged in the last 30 days of the
--   data (can't be judged yet, RDM-15); empty visits (RDM-18 / REL-06); stays without a valid discharge
--   (open or discharged before admitted: RDM-14, RDM-17); planned readmissions (RDM-04); transfers whose
--   next visit is within a day (RDM-07). Empty duplicate copies are not in the fact (RDM-12).
--   A return counts if it is admitted 0-30 days after the discharge and is not an empty visit; a next
--   visit that starts before the discharge (overlap, RDM-11) does not count.
--   Headline = WITHOUT the death rules, because 'expired' is unreliable (ENC-24). The variant WITH them
--   (no index stay ending 'expired' or after a recorded death, no return after a recorded death: RDM-05,
--   RDM-06) is shown beside it.
-- =====================================================================================

-- What: per discharging specialty, and for all specialties together: index stays, readmissions and rate,
--       first without the death rules (headline), then with them.
-- Why:  the Q3 answer ("which specialties keep readmitting patients") on the agreed definition.
WITH
-- What: every visit next to the same person's next visit ("lead" = the value from the next row):
--       its admission date and whether it is empty or after a recorded death. Visits by unknown patients
--       (key -1) are kept apart by their original ID, so they never pair with each other.
-- Why:  a readmission is judged on the pair (stay -> the patient's next visit).
visit_pairs AS (
    SELECT f.encounter_id,
           f.specialty_key,
           f.visit_type,
           f.discharge_date,
           f.discharge_disposition,
           f.is_empty_visit,
           f.after_recorded_death,
           lead(f.admission_date)       OVER person - f.discharge_date AS gap_days,
           lead(f.is_empty_visit)       OVER person                    AS next_is_empty,
           lead(f.after_recorded_death) OVER person                    AS next_after_death
    FROM reporting.fact_encounter f
    WINDOW person AS (PARTITION BY f.patient_key,
                                   CASE WHEN f.patient_key = -1 THEN f.source_patient_id END
                      ORDER BY f.admission_date, f.encounter_id)
),
-- What: the inpatient stays that can start the clock, each with two yes/no answers: readmitted (no
--       death rules) and readmitted with the death rules, plus whether it survives the death rules.
-- Why:  the definition of ADR 0006, in one place.
index_stays AS (
    SELECT v.specialty_key,
           coalesce(v.gap_days BETWEEN 0 AND 30, false)
               AND NOT coalesce(v.next_is_empty, false)                        AS readmitted,
           coalesce(v.discharge_disposition, '') <> 'expired'
               AND NOT v.after_recorded_death                                  AS kept_with_death_rules,
           coalesce(v.gap_days BETWEEN 0 AND 30, false)
               AND NOT coalesce(v.next_is_empty, false)
               AND NOT coalesce(v.next_after_death, false)                     AS readmitted_with_death_rules
    FROM visit_pairs v
    WHERE v.visit_type = 'inpatient'
      AND v.discharge_date IS NOT NULL
      AND v.discharge_date <= (SELECT max(admission_date) FROM reporting.fact_encounter) - 30
      AND NOT v.is_empty_visit
      AND coalesce(v.discharge_disposition, '') <> 'planned_readmission'
      AND NOT (coalesce(v.discharge_disposition, '') = 'transferred' AND coalesce(v.gap_days, 99) <= 1)
)
SELECT coalesce(s.specialty_name, 'All specialties')                                           AS specialty,
       count(*)                                                                                AS index_stays,
       count(*) FILTER (WHERE i.readmitted)                                                    AS readmissions,
       round(100.0 * count(*) FILTER (WHERE i.readmitted) / count(*), 2)                       AS readmission_rate_pct,
       count(*) FILTER (WHERE i.kept_with_death_rules)                                         AS index_stays_death_rules,
       count(*) FILTER (WHERE i.kept_with_death_rules AND i.readmitted_with_death_rules)       AS readmissions_death_rules,
       round(100.0 * count(*) FILTER (WHERE i.kept_with_death_rules AND i.readmitted_with_death_rules)
             / nullif(count(*) FILTER (WHERE i.kept_with_death_rules), 0), 2)                  AS rate_with_death_rules_pct
FROM index_stays i
JOIN reporting.dim_specialty s ON s.specialty_key = i.specialty_key
GROUP BY GROUPING SETS ((s.specialty_name), ())
ORDER BY GROUPING(s.specialty_name), s.specialty_name;
