-- =====================================================================================
-- File:    reporting/load/05_load_fact_encounter.sql
-- Purpose: (Re)loads fact_encounter for the patients in scope: one row per clinical encounter, with its
--          keys, the specialty at the time, the money billed and collected, and a flag for every known
--          problem. Every row a rule removes or changes is written to quality_log.
-- Access:  READS clinical (SELECT only); DELETES and INSERTS the scope's rows in reporting.fact_encounter,
--          its bridges and quality_log. Temporary tables vanish at the end of the session.
-- Run:     through reporting/build_all.sql or reporting/refresh/refresh.sql (needs :run_id, and
--          scope_patients / scope_encounters from 04_choose_scope.sql; dimensions loaded first).
-- Design:  ADR 0001 (grain, specialty, revenue, flags); ADR 0004 (provider row by date); ADR 0005 (delete
--          the scope, then re-insert it, in one transaction: idempotent). Each rule uses the same
--          definition as the finding check it answers, so counts can be compared (reporting/checks/).
--          Built with grouped joins and window functions, never a lookup per row (the clinical tables
--          have no indexes and must not get any).
-- =====================================================================================

-- What: the bills this run handles: those of visits in scope, plus every bill whose visit doesn't exist
--       (two plain joins glued with UNION; never "IN (...) OR ...", which PostgreSQL can only answer by
--       re-scanning the list for every bill once it outgrows memory: that hung the 4x build).
-- Why:  bills for missing visits (BIL-03) belong to no patient, so they are re-checked on every run.
CREATE TEMP TABLE scope_bills AS
SELECT b.billing_id
FROM clinical.billing b
JOIN scope_encounters s ON s.encounter_id = b.encounter_id
UNION
SELECT b.billing_id
FROM clinical.billing b
LEFT JOIN (SELECT encounter_id FROM clinical.encounters) e ON e.encounter_id = b.encounter_id
WHERE e.encounter_id IS NULL;

-- What: row counts for the temporary table.
-- Why:  helps the planner (temporary tables have no statistics until analysed).
ANALYZE scope_bills;

-- What: removes the scope's previous log rows for its visits (R-08, R-13, R-14).
-- Why:  they are logged again below, so the log shows each row once. One table per statement keeps each
--       a plain join (see scope_bills above).
DELETE FROM reporting.quality_log q
USING scope_encounters s
WHERE q.source_table = 'encounters' AND q.source_id = s.encounter_id;

-- What: removes the scope's previous log rows for its bills (R-24, R-25, R-26).
-- Why:  as above.
DELETE FROM reporting.quality_log q
USING scope_bills s
WHERE q.source_table = 'billing' AND q.source_id = s.billing_id;

-- What: removes the scope's previous log rows for its diagnoses (R-02, R-19).
-- Why:  they are logged again in 06_load_bridges.sql.
DELETE FROM reporting.quality_log q
USING clinical.diagnoses d, scope_encounters s
WHERE q.source_table = 'diagnoses' AND q.source_id = d.diagnosis_id AND d.encounter_id = s.encounter_id;

-- What: removes the scope's diagnosis links.
-- Why:  bridges point at the fact, so they go first; they are reloaded in 06_load_bridges.sql.
DELETE FROM reporting.bridge_encounter_diagnosis WHERE encounter_id IN (SELECT encounter_id FROM scope_encounters);

-- What: removes the scope's procedure links.
-- Why:  as above.
DELETE FROM reporting.bridge_encounter_procedure WHERE encounter_id IN (SELECT encounter_id FROM scope_encounters);

-- What: removes the scope's fact rows.
-- Why:  delete-then-insert makes a re-run give the same result; readers keep seeing the old rows until
--       the refresh commits (ADR 0005).
DELETE FROM reporting.fact_encounter WHERE encounter_id IN (SELECT encounter_id FROM scope_encounters);

-- What: the IDs of visits in scope that have at least one diagnosis, procedure or bill.
-- Why:  a visit with none of them is "empty" (REL-03).
CREATE TEMP TABLE documented AS
SELECT encounter_id FROM clinical.diagnoses  WHERE encounter_id IN (SELECT encounter_id FROM scope_encounters)
UNION
SELECT encounter_id FROM clinical.procedures WHERE encounter_id IN (SELECT encounter_id FROM scope_encounters)
UNION
SELECT encounter_id FROM clinical.billing    WHERE encounter_id IN (SELECT encounter_id FROM scope_encounters);

-- What: every bill in scope with two yes/no marks: a copy of an earlier bill (identical apart from
--       billing_id), and a bill for a visit that doesn't exist (anti-join: no matching visit).
-- Why:  copies count money twice (BIL-01, R-24); orphan bills have no visit to sit on (BIL-03, R-25).
--       A copy is always on the same visit as its original, so both are in scope together.
CREATE TEMP TABLE bills_marked AS
SELECT b.*,
       row_number() OVER (PARTITION BY b.encounter_id, b.charge_amount, b.payer_type, b.billed_at,
                                       b.paid_amount, b.payment_status
                          ORDER BY b.billing_id) > 1 AS is_copy,
       e.encounter_id IS NULL                        AS is_orphan
FROM clinical.billing b
JOIN scope_bills sb ON sb.billing_id = b.billing_id
LEFT JOIN (SELECT encounter_id FROM clinical.encounters) e ON e.encounter_id = b.encounter_id;

-- What: per visit, the money from its kept bills: charged (sign corrected), collected, bill count,
--       and whether any bill was paid more than charged.
-- Why:  Q4's measures come from the amounts, never from payment_status (BIL-10). A negative charge is
--       a flipped sign, not a refund (BIL-04, R-26); overpaid bills are kept and flagged (BIL-05, R-27).
CREATE TEMP TABLE bill_totals AS
SELECT encounter_id,
       sum(abs(charge_amount))                                   AS charged_amount,
       sum(paid_amount)                                          AS collected_amount,
       count(*)                                                  AS bill_count,
       bool_or(charge_amount >= 0 AND paid_amount > charge_amount) AS has_overpaid_bill
FROM bills_marked
WHERE NOT is_copy AND NOT is_orphan
GROUP BY encounter_id;

-- What: each patient's recorded death date (earliest discharge of a visit ending 'expired') and how
--       many of their visits end 'expired', for the patients in scope.
-- Why:  visits admitted after that date are impossible (ENC-12); "dying" twice or more shows the value
--       is unreliable (ENC-21). Both are flagged, not deleted (R-15).
CREATE TEMP TABLE patient_deaths AS
SELECT patient_id,
       min(discharge_date) AS death_date,
       count(*)            AS expired_visits
FROM clinical.encounters
WHERE discharge_disposition = 'expired'
  AND patient_id IN (SELECT patient_id FROM scope_patients)
GROUP BY patient_id;

-- What: every visit of the patients in scope with its position among copies (same patient, provider,
--       admission date and visit type, by ID), the discharge of the patient's previous visit ("lag" =
--       the value from the row before), and whether it is documented.
-- Why:  copy_number > 1 on an empty visit = a duplicate copy to exclude (ENC-11, REL-05, R-08);
--       starting before the previous visit ended = an overlap (ENC-14, R-16). Whole patients are in
--       scope, so both windows see all of a patient's visits.
CREATE TEMP TABLE visit_marked AS
SELECT e.*,
       row_number() OVER (PARTITION BY e.patient_id, e.provider_id, e.admission_date, e.visit_type
                          ORDER BY e.encounter_id)                             AS copy_number,
       lag(e.discharge_date) OVER (PARTITION BY e.patient_id
                                   ORDER BY e.admission_date, e.encounter_id) AS previous_discharge,
       d.encounter_id IS NOT NULL                                             AS is_documented
FROM clinical.encounters e
LEFT JOIN documented d ON d.encounter_id = e.encounter_id
WHERE e.patient_id IN (SELECT patient_id FROM scope_patients);

-- What: logs the empty duplicate copies, which are left out of the fact.
-- Why:  R-08: 261 at 1x; the one non-empty "duplicate" pair is two real visits and is kept (REL-13).
INSERT INTO reporting.quality_log (run_id, source_table, source_id, rule_id, finding_id, action, detail)
SELECT :run_id, 'encounters', encounter_id, 'R-08', 'ENC-11', 'EXCLUDE',
       'empty copy of an earlier visit (same patient, provider, admission date, visit type)'
FROM visit_marked
WHERE copy_number > 1 AND NOT is_documented;

-- What: logs every bill copy and every orphan bill (a bill can be both, so it can appear twice), with its
--       amounts in their own columns.
-- Why:  R-24 and R-25: their money is not on any fact row, so it is accounted for here; Q4 shows the bills
--       for missing visits as a reconciliation line from these amounts (ADR 0001), without reading clinical.
INSERT INTO reporting.quality_log (run_id, source_table, source_id, rule_id, finding_id, action, detail,
                                   charge_amount, paid_amount)
SELECT :run_id, 'billing', billing_id, 'R-24', 'BIL-01', 'EXCLUDE',
       'copy of an earlier bill on visit ' || encounter_id, charge_amount, paid_amount
FROM bills_marked WHERE is_copy
UNION ALL
SELECT :run_id, 'billing', billing_id, 'R-25', 'BIL-03', 'EXCLUDE',
       'bill for visit ' || encounter_id || ' that does not exist', charge_amount, paid_amount
FROM bills_marked WHERE is_orphan;

-- What: logs every negative charge whose sign is corrected.
-- Why:  R-26: the raw value stays in the log; the fact holds the corrected one.
INSERT INTO reporting.quality_log (run_id, source_table, source_id, rule_id, finding_id, action, detail,
                                   charge_amount, paid_amount)
SELECT :run_id, 'billing', billing_id, 'R-26', 'BIL-04', 'STANDARDISE',
       'charge ' || charge_amount || ' -> ' || abs(charge_amount), charge_amount, paid_amount
FROM bills_marked
WHERE charge_amount < 0;

-- What: logs the visits whose discharge date is blanked (discharged before admitted) and the open visits
--       whose discharge outcome is blanked.
-- Why:  R-13: a reversed date can't start a 30-day clock (ENC-10); R-14: an outcome can't be known
--       before discharge (ENC-09).
INSERT INTO reporting.quality_log (run_id, source_table, source_id, rule_id, finding_id, action, detail)
SELECT :run_id, 'encounters', encounter_id, 'R-13', 'ENC-10', 'NULL',
       'discharge ' || discharge_date || ' before admission ' || admission_date || '; discharge set to unknown'
FROM visit_marked
WHERE discharge_date < admission_date AND NOT (copy_number > 1 AND NOT is_documented)
UNION ALL
SELECT :run_id, 'encounters', encounter_id, 'R-14', 'ENC-09', 'NULL',
       'open visit with outcome ''' || discharge_disposition || '''; outcome set to unknown'
FROM visit_marked
WHERE discharge_date IS NULL AND discharge_disposition IS NOT NULL AND NOT (copy_number > 1 AND NOT is_documented);

-- What: fills the fact table: every visit except the empty copies, with its dimension keys, the
--       specialty at the time, its money and its flags.
-- Why:  the grain of ADR 0001. Specialty (SPA-10, R-17): the department's specialty where recorded
--       (from 2025-07-01); otherwise the specialty of the provider's Type 2 row valid on the admission
--       date; for unknown providers, the visit's own specialty.
INSERT INTO reporting.fact_encounter (
    encounter_id, admission_date_key, discharge_date_key, patient_key, provider_key, department_key,
    specialty_key, visit_type, admission_date, discharge_date, length_of_stay_days, discharge_disposition,
    admission_source, source_patient_id, visit_specialty_id, specialty_source,
    charged_amount, collected_amount, bill_count,
    is_empty_visit, is_open, dates_reversed, after_recorded_death, repeated_death, overlaps_previous,
    specialty_differs, unknown_patient, unknown_provider, has_overpaid_bill, loaded_run_id)
WITH
-- What: each kept visit with its cleaned discharge date and its chosen specialty and source.
-- Why:  computed once here, used for several columns below.
chosen AS (
    SELECT v.*,
           CASE WHEN v.discharge_date >= v.admission_date THEN v.discharge_date END AS discharge_clean,
           coalesce(dp.provider_key, -1)                                         AS provider_key,
           coalesce(dd.department_key, -1)                                       AS department_key,
           CASE WHEN dd.specialty_key IS NOT NULL THEN dd.specialty_key
                WHEN dp.provider_key IS NOT NULL  THEN ps.specialty_key
                ELSE vs.specialty_key END                                        AS specialty_key,
           CASE WHEN dd.specialty_key IS NOT NULL THEN 'department'
                WHEN dp.provider_key IS NOT NULL  THEN 'provider_history'
                ELSE 'visit' END                                                 AS specialty_source,
           vs.specialty_key                                                      AS visit_specialty_key
    FROM visit_marked v
    -- What: the provider's Type 2 row valid on the admission date (none for unknown providers -> -1).
    -- Why:  ADR 0004: match by date, never by "current"; the row's specialty is the one practised then.
    LEFT JOIN reporting.dim_provider dp
           ON dp.provider_id = v.provider_id
          AND v.admission_date BETWEEN dp.valid_from AND dp.valid_to
    LEFT JOIN reporting.dim_specialty ps  ON ps.specialty_id  = dp.specialty_id
    -- What: the department where the visit took place (none recorded before 2025-07-01 -> -1).
    -- Why:  R-12; and its specialty is the first choice for the specialty at the time.
    LEFT JOIN reporting.dim_department dd ON dd.department_id = v.department_id
    -- What: the visit's own specialty, as recorded (inner join).
    -- Why:  safe because every visit has a valid specialty (ENC-06 = 0); if one ever didn't, the visit would
    --       drop out here and check V-01 (visits = fact + excluded copies) would fail and stop verify_all.
    JOIN reporting.dim_specialty vs       ON vs.specialty_id  = v.specialty_id
    WHERE NOT (v.copy_number > 1 AND NOT v.is_documented)
)
SELECT c.encounter_id,
       to_char(c.admission_date, 'YYYYMMDD')::integer,
       to_char(c.discharge_clean, 'YYYYMMDD')::integer,
       coalesce(pt.patient_key, -1),
       c.provider_key,
       c.department_key,
       c.specialty_key,
       c.visit_type,
       c.admission_date,
       c.discharge_clean,
       c.discharge_clean - c.admission_date,
       CASE WHEN c.discharge_date IS NULL THEN NULL ELSE c.discharge_disposition END,
       c.admission_source,
       c.patient_id,
       c.specialty_id,
       c.specialty_source,
       coalesce(bt.charged_amount, 0),
       coalesce(bt.collected_amount, 0),
       coalesce(bt.bill_count, 0),
       NOT c.is_documented,
       c.discharge_date IS NULL,
       coalesce(c.discharge_date < c.admission_date, false),
       coalesce(c.admission_date > pd.death_date, false),
       coalesce(c.discharge_disposition = 'expired', false) AND coalesce(pd.expired_visits, 0) > 1,
       coalesce(c.admission_date < c.previous_discharge, false),
       c.specialty_key <> c.visit_specialty_key,
       pt.patient_key IS NULL,
       c.provider_key = -1,
       coalesce(bt.has_overpaid_bill, false),
       :run_id
FROM chosen c
-- What: the person's row in dim_patient: the original's ID for merged copies (R-04).
-- Why:  one person, one key: correct distinct patients (Q1) and readmissions across copies (Q3).
LEFT JOIN reporting.patient_merge_log ml ON ml.source_patient_id = c.patient_id
LEFT JOIN reporting.dim_patient pt       ON pt.patient_id = coalesce(ml.master_patient_id, c.patient_id)
LEFT JOIN bill_totals bt                 ON bt.encounter_id = c.encounter_id
LEFT JOIN patient_deaths pd              ON pd.patient_id = c.patient_id;
