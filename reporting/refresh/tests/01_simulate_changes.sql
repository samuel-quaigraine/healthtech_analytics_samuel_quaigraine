-- =====================================================================================
-- File:    reporting/refresh/tests/01_simulate_changes.sql
-- Purpose: Simulates one night of changes in the TEST database's copy of the clinical data: a new visit,
--          a provider who moves department, two open visits that get discharged (one with a late
--          procedure), a new duplicate patient, a correction to an old visit, and one bad diagnosis code.
-- Access:  WRITES the clinical tables of healthtech_refresh_test ONLY. The first statement stops the file
--          on any other database.
-- Run:     by reporting/refresh/tests/run_refresh_tests.sh.
-- =====================================================================================

\set ON_ERROR_STOP 1

-- What: stops with an error unless this is the test database (the cast of a sentence to a number fails
--       and prints the sentence).
-- Why:  this file changes data; it must never run against a real database.
SELECT ('REFUSING: this is not the test database but ' || current_database())::integer
WHERE current_database() <> 'healthtech_refresh_test';

-- What: the next free IDs and a few existing values to reuse (an undotted stroke code and its
--       description, a procedure, a payer type and a payment status).
-- Why:  the new rows must look like real ones and not collide with existing IDs.
SELECT max(encounter_id) AS e0 FROM clinical.encounters \gset
SELECT max(patient_id)   AS p0 FROM clinical.patients   \gset
SELECT max(diagnosis_id) AS d0 FROM clinical.diagnoses  \gset
SELECT max(procedure_id) AS r0 FROM clinical.procedures \gset
SELECT max(billing_id)   AS b0 FROM clinical.billing    \gset
SELECT icd10_description AS stroke_desc FROM clinical.diagnoses WHERE icd10_code IN ('I639', 'I63.9') LIMIT 1 \gset
SELECT cpt_code, cpt_description FROM clinical.procedures ORDER BY cpt_code LIMIT 1 \gset
SELECT min(payer_type) AS payer, min(payment_status) AS pay_status FROM clinical.billing \gset

-- What: the people and visits the scenario uses: two providers who never moved (M will move, X stays),
--       the department M moves to (another specialty), an existing patient, a patient to copy, an open
--       August visit, an open older visit, and an old outpatient visit to correct whose patient is
--       touched by nothing else.
-- Why:  chosen from the data so the test works on any copy of the 1x sample.
SELECT min(provider_id) AS prov_m FROM reporting.dim_provider WHERE history_basis = 'assumed' \gset
SELECT min(provider_id) AS prov_x FROM reporting.dim_provider
WHERE history_basis = 'assumed' AND provider_id > :prov_m \gset
SELECT p.department_id AS dept_x, p.specialty_id AS spec_x FROM clinical.providers p WHERE p.provider_id = :prov_x \gset
SELECT min(d.department_id) AS dept_new
FROM clinical.departments d
JOIN clinical.providers p ON p.provider_id = :prov_m
JOIN clinical.departments cur ON cur.department_id = p.department_id
WHERE d.department_name <> cur.department_name \gset
SELECT s.specialty_id AS spec_new
FROM clinical.departments d JOIN clinical.specialties s ON s.specialty_name = d.department_name
WHERE d.department_id = :dept_new \gset
SELECT min(patient_id) AS pat_e2 FROM reporting.dim_patient WHERE patient_key > 0 AND merged_copies = 0 \gset
SELECT min(patient_id) AS pat_q FROM reporting.dim_patient
WHERE patient_key > 0 AND merged_copies = 0 AND NOT possible_duplicate AND patient_id > :pat_e2 \gset
SELECT min(encounter_id) AS enc_c FROM reporting.fact_encounter
WHERE is_open AND admission_date >= DATE '2026-08-01' \gset
SELECT min(encounter_id) AS enc_d FROM reporting.fact_encounter
WHERE is_open AND admission_date < DATE '2026-08-01' \gset
SELECT min(f.encounter_id) AS enc_g
FROM reporting.fact_encounter f
WHERE f.visit_type = 'outpatient' AND NOT f.is_empty_visit AND f.admission_date < DATE '2025-06-01'
  AND f.source_patient_id NOT IN (SELECT source_patient_id FROM reporting.fact_encounter
                                  WHERE is_open OR encounter_id IN (:enc_c, :enc_d))
  AND f.source_patient_id NOT IN (:pat_e2, :pat_q) \gset

-- What: remembers every chosen ID in a small table of the test database.
-- Why:  02_check_scenario.sql reads them to check the refresh handled each change.
CREATE TABLE public.refresh_test_ids (name text PRIMARY KEY, id bigint NOT NULL);
-- What: fills it.
-- Why:  as above.
INSERT INTO public.refresh_test_ids VALUES
    ('e1_new_visit', :e0 + 1), ('e2_moved_provider_visit', :e0 + 2), ('e3_copy_patient_visit', :e0 + 3),
    ('patient_new', :p0 + 1), ('patient_copy', :p0 + 2), ('patient_q', :pat_q), ('patient_e2', :pat_e2),
    ('provider_m', :prov_m), ('provider_x', :prov_x), ('dept_new', :dept_new), ('spec_new', :spec_new),
    ('enc_c_open_august', :enc_c), ('enc_d_open_older', :enc_d), ('enc_g_old_corrected', :enc_g),
    ('diag_bad', :d0 + 4), ('proc_late', :r0 + 2), ('bill_negative', :b0 + 1);

-- What: (a) a new patient, and their new inpatient visit on 2026-12-01 with provider X in X's department,
--       an undotted stroke code, a procedure and a NEGATIVE charge.
-- Why:  tests that tonight's new visit arrives with the dot fixed (R-02) and the sign corrected (R-26).
INSERT INTO clinical.patients VALUES
    (:p0 + 1, 'Ama', 'Refreshtest', DATE '1980-05-05', 'F', 'Accra', 'Greater Accra', DATE '2026-11-30');
-- What: the new visit itself.
-- Why:  as above.
INSERT INTO clinical.encounters VALUES
    (:e0 + 1, :p0 + 1, :prov_x, :dept_x, 'inpatient', DATE '2026-12-01', DATE '2026-12-02', 'referral', 'home', :spec_x);
-- What: its diagnosis (undotted), procedure and bill (negative charge).
-- Why:  as above.
INSERT INTO clinical.diagnoses  VALUES (:d0 + 1, :e0 + 1, 'I639', :'stroke_desc', true, DATE '2026-12-01');
-- What: its procedure.
-- Why:  as above.
INSERT INTO clinical.procedures VALUES (:r0 + 1, :e0 + 1, :'cpt_code', :'cpt_description', DATE '2026-12-01', :prov_x);
-- What: its bill, with a flipped sign.
-- Why:  as above.
INSERT INTO clinical.billing    VALUES (:b0 + 1, :e0 + 1, -500.00, :'payer', DATE '2026-12-01', 0.00, :'pay_status');

-- What: (b) provider M moves to another department and specialty, and sees a patient there on 2026-12-02.
-- Why:  tests the Type 2 change check: M's open row is closed on 2026-12-01 and a new one opens on the
--       date of the first visit in the new department (ADR 0004).
UPDATE clinical.providers SET department_id = :dept_new, specialty_id = :spec_new WHERE provider_id = :prov_m;
-- What: M's first visit in the new department.
-- Why:  as above; the front end writes the provider's current specialty on the visit.
INSERT INTO clinical.encounters VALUES
    (:e0 + 2, :pat_e2, :prov_m, :dept_new, 'inpatient', DATE '2026-12-02', DATE '2026-12-03', 'referral', 'home', :spec_new);
-- What: its diagnosis.
-- Why:  a documented visit, not an empty one.
INSERT INTO clinical.diagnoses VALUES (:d0 + 2, :e0 + 2, 'I63.9', :'stroke_desc', true, DATE '2026-12-02');
-- What: its bill.
-- Why:  as above.
INSERT INTO clinical.billing   VALUES (:b0 + 2, :e0 + 2, 1200.00, :'payer', DATE '2026-12-02', 600.00, :'pay_status');

-- What: (c) the open August visit is discharged, and a late procedure arrives for it; (d) an older open
--       visit is finally closed.
-- Why:  both are outside the 31-day window; they must be picked up because they were open (ADR 0005).
UPDATE clinical.encounters
SET discharge_date = admission_date + 3, discharge_disposition = 'home'
WHERE encounter_id IN (:enc_c, :enc_d);
-- What: the late procedure on visit c.
-- Why:  procedures arrive up to 25 days after admission (REL-15).
INSERT INTO clinical.procedures
SELECT :r0 + 2, :enc_c, :'cpt_code', :'cpt_description', admission_date + 2, provider_id
FROM clinical.encounters WHERE encounter_id = :enc_c;

-- What: (f) a second copy of patient Q is registered (same details, new ID) and has a visit on 2026-12-01.
-- Why:  tests that a new duplicate is merged into the original and its visit counted under the original.
INSERT INTO clinical.patients
SELECT :p0 + 2, first_name, last_name, date_of_birth, sex, city, region, registered_at
FROM clinical.patients WHERE patient_id = :pat_q;
-- What: the copy's visit.
-- Why:  as above.
INSERT INTO clinical.encounters VALUES
    (:e0 + 3, :p0 + 2, :prov_x, :dept_x, 'outpatient', DATE '2026-12-01', DATE '2026-12-01', 'walk-in', 'home', :spec_x);
-- What: its diagnosis.
-- Why:  a documented visit, not an empty one.
INSERT INTO clinical.diagnoses VALUES (:d0 + 3, :e0 + 3, 'I63.9', :'stroke_desc', true, DATE '2026-12-01');

-- What: (g) an old outpatient visit from before June 2025 is corrected to inpatient.
-- Why:  nothing records when a row changed, so the nightly can't see this; the weekly rebuild must (ADR 0005).
UPDATE clinical.encounters SET visit_type = 'inpatient' WHERE encounter_id = :enc_g;

-- What: (h) one diagnosis on the new visit arrives with an impossible code 'BAD'.
-- Why:  the refresh must fail on it, roll back completely and record the failure (ADR 0005).
INSERT INTO clinical.diagnoses VALUES (:d0 + 4, :e0 + 1, 'BAD', 'typing error', false, DATE '2026-12-01');

-- What: shows the chosen IDs.
-- Why:  the test output records exactly what was changed.
SELECT name, id FROM public.refresh_test_ids ORDER BY name;
