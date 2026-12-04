-- =====================================================================================
-- File:    reporting/refresh/tests/03_check_scenario.sql
-- Purpose: Checks that the refresh handled every simulated change (01_simulate_changes.sql): one row per
--          test, with what was expected, what was found, and PASS / FAIL.
-- Access:  Read-only.
-- Run:     by reporting/refresh/tests/run_refresh_tests.sh, with the psql variable stage set to
--          after_nightly or after_weekly (the old-visit correction is only expected after the weekly run).
-- =====================================================================================

-- What: one row per test (T-01..T-09): description, expected, actual, PASS / FAIL.
-- Why:  shows, change by change, that tonight's data reached the reporting layer correctly.
WITH
-- What: the IDs the simulation chose, one column each.
-- Why:  the tests below compare the reporting rows of exactly those records.
ids AS (
    SELECT max(id) FILTER (WHERE name = 'e1_new_visit')            AS e1,
           max(id) FILTER (WHERE name = 'e2_moved_provider_visit') AS e2,
           max(id) FILTER (WHERE name = 'e3_copy_patient_visit')   AS e3,
           max(id) FILTER (WHERE name = 'patient_q')               AS pat_q,
           max(id) FILTER (WHERE name = 'patient_copy')            AS pat_copy,
           max(id) FILTER (WHERE name = 'provider_m')              AS prov_m,
           max(id) FILTER (WHERE name = 'dept_new')                AS dept_new,
           max(id) FILTER (WHERE name = 'spec_new')                AS spec_new,
           max(id) FILTER (WHERE name = 'enc_c_open_august')       AS enc_c,
           max(id) FILTER (WHERE name = 'enc_d_open_older')        AS enc_d,
           max(id) FILTER (WHERE name = 'enc_g_old_corrected')     AS enc_g,
           max(id) FILTER (WHERE name = 'proc_late')               AS proc_late
    FROM public.refresh_test_ids
),
-- What: every test as (id, description, expected, actual).
-- Why:  one list, judged in the final SELECT.
tests (test_id, description, expected, actual) AS (
    -- What: the new visit is loaded, its specialty taken from its department.
    -- Why:  (a) tonight's visit must arrive.
    SELECT 'T-01', 'New visit loaded, specialty from its department',
           'department',
           (SELECT specialty_source FROM reporting.fact_encounter f, ids WHERE f.encounter_id = ids.e1)
    UNION ALL
    -- What: its negative charge is sign-corrected.
    -- Why:  R-26 on new data.
    SELECT 'T-02', 'New visit charged 500.00 (sign of -500.00 corrected)', '500.00',
           (SELECT charged_amount::text FROM reporting.fact_encounter f, ids WHERE f.encounter_id = ids.e1)
    UNION ALL
    -- What: its undotted code is linked as I63.9.
    -- Why:  R-02 on new data.
    SELECT 'T-03', 'New visit''s code I639 linked as I63.9', 'I63.9',
           (SELECT string_agg(dg.icd10_code, ',') FROM reporting.bridge_encounter_diagnosis b
              JOIN reporting.dim_diagnosis dg ON dg.diagnosis_key = b.diagnosis_key, ids
             WHERE b.encounter_id = ids.e1)
    UNION ALL
    -- What: provider M's history: the previous open row now ends 2026-12-01, a new open row starts
    --       2026-12-02 (first visit in the new department) in the new department.
    -- Why:  (b) the Type 2 change check (ADR 0004).
    SELECT 'T-04', 'Moved provider: old row closed 2026-12-01, new open row from 2026-12-02 in new department',
           'closed 2026-12-01 | open 2026-12-02 dept ' || (SELECT dept_new FROM ids),
           (SELECT 'closed ' || max(valid_to) FILTER (WHERE NOT is_current AND history_basis = 'recorded')
                   || ' | open ' || max(valid_from) FILTER (WHERE is_current)
                   || ' dept ' || max(department_id) FILTER (WHERE is_current)
              FROM reporting.dim_provider d, ids WHERE d.provider_id = ids.prov_m)
    UNION ALL
    -- What: M's new visit points at the new row and is reported under the new specialty.
    -- Why:  past visits keep the old row; new ones use the new one.
    SELECT 'T-05', 'Moved provider''s new visit on the new row, under the new specialty',
           'current row, specialty ' || (SELECT spec_new FROM ids),
           (SELECT CASE WHEN d.is_current THEN 'current row' ELSE 'old row' END || ', specialty ' || s.specialty_id
              FROM reporting.fact_encounter f
              JOIN reporting.dim_provider d  ON d.provider_key  = f.provider_key
              JOIN reporting.dim_specialty s ON s.specialty_key = f.specialty_key, ids
             WHERE f.encounter_id = ids.e2)
    UNION ALL
    -- What: the two open visits are now closed in reporting, and the late procedure is linked.
    -- Why:  (c), (d): outside the window but in scope because they were open (ADR 0005, REL-15).
    SELECT 'T-06', 'Open visits discharged since the last run are closed in reporting',
           '0 still open',
           (SELECT count(*) FILTER (WHERE is_open) || ' still open'
              FROM reporting.fact_encounter f, ids WHERE f.encounter_id IN (ids.enc_c, ids.enc_d))
    UNION ALL
    -- What: checks the late procedure added to the August visit is linked in the bridge.
    -- Why:  late-arriving rows inside the refresh window must be picked up.
    SELECT 'T-07', 'Late procedure on the August visit is linked', '1',
           (SELECT count(*)::text FROM reporting.bridge_encounter_procedure b, ids
             WHERE b.encounter_id = ids.enc_c AND b.performed_at = (SELECT admission_date + 2
                                                                     FROM reporting.fact_encounter
                                                                     WHERE encounter_id = ids.enc_c))
    UNION ALL
    -- What: the new duplicate patient is merged into the original, and its visit counts under the original.
    -- Why:  (f): R-04 on new data.
    SELECT 'T-08', 'New duplicate patient merged; its visit counted under the original',
           'merged into ' || (SELECT pat_q FROM ids) || ', visit under ' || (SELECT pat_q FROM ids),
           (SELECT 'merged into ' || ml.master_patient_id || ', visit under ' || p.patient_id
              FROM ids
              JOIN reporting.patient_merge_log ml ON ml.source_patient_id = ids.pat_copy
              JOIN reporting.fact_encounter f     ON f.encounter_id = ids.e3
              JOIN reporting.dim_patient p        ON p.patient_key = f.patient_key)
    UNION ALL
    -- What: the corrected old visit: still the old value after a nightly (known limit), the new one after
    --       the weekly rebuild.
    -- Why:  (g): proves why ADR 0005 keeps a weekly full rebuild.
    SELECT 'T-09', 'Correction to an old, untouched visit (' || :'stage' || ')',
           CASE WHEN :'stage' = 'after_weekly' THEN 'inpatient' ELSE 'outpatient (not seen until the weekly run)' END,
           (SELECT visit_type || CASE WHEN :'stage' = 'after_weekly' THEN ''
                                      ELSE ' (not seen until the weekly run)' END
              FROM reporting.fact_encounter f, ids WHERE f.encounter_id = ids.enc_g)
)
-- What: the tests with PASS / FAIL.
-- Why:  the refresh is accepted only if every test passes.
SELECT test_id, description, CASE WHEN expected = actual THEN 'PASS' ELSE 'FAIL' END AS result, expected, actual
FROM tests
ORDER BY test_id;
