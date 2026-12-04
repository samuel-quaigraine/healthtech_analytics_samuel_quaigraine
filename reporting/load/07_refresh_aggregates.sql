-- =====================================================================================
-- File:    reporting/load/07_refresh_aggregates.sql
-- Purpose: Rebuilds the four pre-computed tables (C1-C4, ADR 0003) from the fact and the bridges.
-- Access:  READS the reporting fact, bridges and dimensions; DELETES and INSERTS the four agg tables.
-- Run:     through reporting/build_all.sql or reporting/refresh/refresh.sql, after the fact and bridges,
--          inside the same transaction: readers never see a summary out of step with the detail.
-- Design:  ADR 0003. Rebuilt whole on every run (not just the scope): a few hundred rows each except C3,
--          and whole rebuilds can't drift. Each rule is the same as in reporting/queries/from_fact/, and
--          the exported answers of the two versions are compared byte for byte (reporting/README.md).
-- =====================================================================================

-- What: empties C1 before rebuilding it.
-- Why:  a full rebuild in the run's transaction; readers keep the old rows until COMMIT (ADR 0005).
DELETE FROM reporting.agg_monthly_workload;

-- What: C1: per specialty at the time, visit type and admission month: visits with a diagnosis, procedure
--       or bill, distinct people among them, and empty visits.
-- Why:  the Q1 rules of ADR 0001 (reporting/queries/from_fact/q1_specialty_workload.sql), computed once.
INSERT INTO reporting.agg_monthly_workload (specialty_key, visit_type, year_month, encounters,
                                            distinct_patients, empty_encounters)
SELECT f.specialty_key,
       f.visit_type,
       d.year_month,
       count(*) FILTER (WHERE NOT f.is_empty_visit),
       count(DISTINCT f.patient_key) FILTER (WHERE NOT f.is_empty_visit),
       count(*) FILTER (WHERE f.is_empty_visit)
FROM reporting.fact_encounter f
JOIN reporting.dim_date d ON d.date_key = f.admission_date_key
GROUP BY f.specialty_key, f.visit_type, d.year_month;

-- What: empties C2 before rebuilding it.
-- Why:  as above.
DELETE FROM reporting.agg_condition_treatment_pairs;

-- What: C2: per condition-procedure pair, visits together, visits with each side and the base (visits
--       with at least one diagnosis and one procedure).
-- Why:  the Q2 rules of ADR 0002 (reporting/queries/from_fact/q2_conditions_treatments.sql). One row of
--       the bridge join is one visit with that pair (the bridges' primary keys), so count(*) = distinct visits.
INSERT INTO reporting.agg_condition_treatment_pairs (diagnosis_key, procedure_key, visits_together,
                                                     visits_with_diagnosis, visits_with_procedure, base_visits)
WITH
-- What: visits per condition-procedure pair.
-- Why:  the "visits together" count.
pairs AS (
    SELECT bd.diagnosis_key, bp.procedure_key, count(*) AS visits_together
    FROM reporting.bridge_encounter_diagnosis bd
    JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_id = bd.encounter_id
    GROUP BY bd.diagnosis_key, bp.procedure_key
),
-- What: per condition, the visits that have it and at least one procedure (semi-join: keep the row if a
--       match exists, without multiplying it).
-- Why:  one side of the "expected if random" formula.
diagnosis_totals AS (
    SELECT bd.diagnosis_key, count(*) AS visits_with_diagnosis
    FROM reporting.bridge_encounter_diagnosis bd
    WHERE bd.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_procedure)
    GROUP BY bd.diagnosis_key
),
-- What: per procedure, the visits that have it and at least one diagnosis.
-- Why:  the other side of the formula.
procedure_totals AS (
    SELECT bp.procedure_key, count(*) AS visits_with_procedure
    FROM reporting.bridge_encounter_procedure bp
    WHERE bp.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_diagnosis)
    GROUP BY bp.procedure_key
),
-- What: the number of visits with at least one diagnosis and at least one procedure.
-- Why:  the base of the formula.
base AS (
    SELECT count(*) AS base_visits
    FROM reporting.fact_encounter f
    WHERE f.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_diagnosis)
      AND f.encounter_id IN (SELECT encounter_id FROM reporting.bridge_encounter_procedure)
)
SELECT p.diagnosis_key, p.procedure_key, p.visits_together,
       dt.visits_with_diagnosis, pt.visits_with_procedure, b.base_visits
FROM pairs p
JOIN diagnosis_totals dt ON dt.diagnosis_key = p.diagnosis_key
JOIN procedure_totals pt ON pt.procedure_key = p.procedure_key
CROSS JOIN base b;

-- What: empties C3 before rebuilding it.
-- Why:  as above.
DELETE FROM reporting.readmission_index_stay;

-- What: C3: every closed, documented inpatient or emergency stay, with its next visit (same merged person;
--       unknown patients kept apart by their original ID) and a yes/no column per hole of the definition.
-- Why:  the Q3 rules of ADR 0006 (reporting/queries/from_fact/q3_readmissions.sql), with the pairing done
--       once; emergency stays and the return's visit type are kept for Dr. Mensah's two open choices.
INSERT INTO reporting.readmission_index_stay (encounter_id, specialty_key, visit_type, discharge_date,
                                              is_judgeable, is_planned_readmission, is_transfer_next_day,
                                              is_alive, next_visit_type, is_readmitted, is_readmitted_death_rules)
WITH
-- What: every visit next to the same person's next visit ("lead" = the value from the next row).
-- Why:  a readmission is judged on the pair (stay -> the patient's next visit).
visit_pairs AS (
    SELECT f.encounter_id, f.specialty_key, f.visit_type, f.discharge_date, f.discharge_disposition,
           f.is_empty_visit, f.after_recorded_death,
           lead(f.admission_date) OVER person - f.discharge_date AS gap_days,
           lead(f.visit_type)           OVER person              AS next_visit_type,
           lead(f.is_empty_visit)       OVER person              AS next_is_empty,
           lead(f.after_recorded_death) OVER person              AS next_after_death
    FROM reporting.fact_encounter f
    WINDOW person AS (PARTITION BY f.patient_key,
                                   CASE WHEN f.patient_key = -1 THEN f.source_patient_id END
                      ORDER BY f.admission_date, f.encounter_id)
)
SELECT v.encounter_id,
       v.specialty_key,
       v.visit_type,
       v.discharge_date,
       v.discharge_date <= (SELECT max(admission_date) FROM reporting.fact_encounter) - 30,
       coalesce(v.discharge_disposition, '') = 'planned_readmission',
       coalesce(v.discharge_disposition, '') = 'transferred' AND coalesce(v.gap_days, 99) <= 1,
       coalesce(v.discharge_disposition, '') <> 'expired' AND NOT v.after_recorded_death,
       CASE WHEN v.gap_days IS NOT NULL THEN v.next_visit_type END,
       coalesce(v.gap_days BETWEEN 0 AND 30, false) AND NOT coalesce(v.next_is_empty, false),
       coalesce(v.gap_days BETWEEN 0 AND 30, false) AND NOT coalesce(v.next_is_empty, false)
           AND NOT coalesce(v.next_after_death, false)
FROM visit_pairs v
WHERE v.visit_type IN ('inpatient', 'emergency')
  AND v.discharge_date IS NOT NULL
  AND NOT v.is_empty_visit;

-- What: empties C4 before rebuilding it.
-- Why:  as above.
DELETE FROM reporting.agg_monthly_revenue;

-- What: C4: per specialty at the time and admission month: visits billed, bills, charged and collected.
-- Why:  the Q4 rules of ADR 0001 (reporting/queries/from_fact/q4_revenue.sql), computed once.
INSERT INTO reporting.agg_monthly_revenue (specialty_key, year_month, visits_billed, bills, charged, collected)
SELECT f.specialty_key,
       d.year_month,
       count(*) FILTER (WHERE f.bill_count > 0),
       sum(f.bill_count),
       sum(f.charged_amount),
       sum(f.collected_amount)
FROM reporting.fact_encounter f
JOIN reporting.dim_date d ON d.date_key = f.admission_date_key
GROUP BY f.specialty_key, d.year_month;
