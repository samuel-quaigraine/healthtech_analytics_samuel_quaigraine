-- =====================================================================================
-- File:    improvement/monitor/tests/scenario.sql
-- Purpose: Breaks one thing in the TEST database so the monitor test can check the right alarm goes off.
--          psql variable scenario: failed_run | stuck_run | break_summary | fast_history | clear_fast_history
--          | add_empty_visits | drop_two_hospitals.
-- Access:  WRITES the test database healthtech_monitor_test ONLY (its reporting log / summary tables, or its
--          copy of the clinical data). The first statement stops the file on any other database.
-- Run:     by improvement/monitor/tests/run_monitor_tests.sh.
-- =====================================================================================

\set ON_ERROR_STOP 1

-- What: stops with an error unless this is the monitor's test database (the cast of a sentence to a number
--       fails and prints the sentence).
-- Why:  this file changes data; it must never run against a real database.
SELECT ('REFUSING: this is not the monitor test database but ' || current_database())::integer
WHERE current_database() <> 'healthtech_monitor_test';

-- What: one yes/no per scenario, from the psql variable.
-- Why:  psql's \if needs a ready-made true/false.
SELECT :'scenario' = 'failed_run'         AS s_failed,
       :'scenario' = 'stuck_run'          AS s_stuck,
       :'scenario' = 'break_summary'      AS s_break,
       :'scenario' = 'fast_history'       AS s_fast,
       :'scenario' = 'clear_fast_history' AS s_clear,
       :'scenario' = 'add_empty_visits'   AS s_empty,
       :'scenario' = 'drop_two_hospitals' AS s_drop
\gset

\if :s_failed
-- What: records a refresh run that failed just now (after the last success).
-- Why:  M-01 must turn RED: the reports would still show the previous day's data.
INSERT INTO reporting.refresh_log (run_type, started_at, finished_at, as_of, status, message)
VALUES ('nightly', clock_timestamp() - interval '1 minute', clock_timestamp(), DATE '2026-09-01', 'failed',
        'test: simulated failure');
\endif

\if :s_stuck
-- What: records a refresh run that started two hours ago and never finished.
-- Why:  M-02 must turn RED: no run should take more than an hour.
INSERT INTO reporting.refresh_log (run_type, started_at, as_of, status, message)
VALUES ('nightly', clock_timestamp() - interval '2 hours', DATE '2026-09-01', 'running', 'test: simulated stuck run');
\endif

\if :s_break
-- What: deletes one month of one specialty from the pre-computed revenue table.
-- Why:  M-06 must turn RED: the summary no longer matches the detail (checks V-42, V-43).
DELETE FROM reporting.agg_monthly_revenue
WHERE (specialty_key, year_month) = (SELECT specialty_key, year_month FROM reporting.agg_monthly_revenue
                                     ORDER BY specialty_key, year_month LIMIT 1);
\endif

\if :s_fast
-- What: adds seven earlier nightly runs that each took one second.
-- Why:  after the next real nightly (about 10 s at 1x), M-05 must turn RED: more than 3 times its usual time.
INSERT INTO reporting.refresh_log (run_type, started_at, finished_at, as_of, data_through, status, message)
SELECT 'nightly', t, t + interval '1 second', DATE '2026-09-01', DATE '2026-08-31', 'success', 'test: fake fast run'
FROM generate_series(clock_timestamp() - interval '7 days', clock_timestamp() - interval '1 day', interval '1 day') AS g(t);
\endif

\if :s_clear
-- What: removes the fake fast runs again.
-- Why:  the later scenarios must not inherit M-05's alarm.
DELETE FROM reporting.refresh_log WHERE message = 'test: fake fast run';
\endif

\if :s_empty
-- What: adds 300 empty visits (no diagnosis, procedure or bill) admitted in the last week of the data, for
--       existing patients and providers, in the test copy of the clinical data.
-- Why:  after the next nightly, M-08 must turn RED: empty visits jump far above their usual 2%.
-- Note: the column list names all ten columns of clinical.encounters (source/schema.sql), so none is left to
--       a default. Only encounter_id is NOT NULL there (the primary key), and it is given.
INSERT INTO clinical.encounters (encounter_id, patient_id, provider_id, department_id, visit_type, admission_date,
                                 discharge_date, admission_source, discharge_disposition, specialty_id)
SELECT (SELECT max(encounter_id) FROM clinical.encounters) + d.n,
       d.patient_id, d.provider_id, d.department_id, 'outpatient', DATE '2026-08-25' + (d.n % 7)::integer,
       DATE '2026-08-25' + (d.n % 7)::integer, 'walk-in', 'home', d.specialty_id
FROM (SELECT e.*, row_number() OVER (ORDER BY e.encounter_id) AS n   -- 300 August visits lend their patient,
      FROM clinical.encounters e                                     -- provider, department and specialty
      WHERE e.admission_date >= DATE '2026-08-01'
      ORDER BY e.encounter_id
      LIMIT 300) d;
\endif

\if :s_drop
-- What: deletes the last 7 days' visits of two of the three hospitals (every hospital except the one with the
--       lowest ID), with their diagnoses, procedures and bills, from the test copy of the clinical data.
-- Why:  after the next nightly, M-07 must turn RED: as if two hospitals' feeds had stopped. The third hospital
--       still sends visits, so the latest visit stays current and only the volume shows the gap.
CREATE TEMP TABLE last_week AS
SELECT e.encounter_id
FROM clinical.encounters e
JOIN clinical.departments d ON d.department_id = e.department_id
WHERE e.admission_date > (SELECT max(admission_date) FROM clinical.encounters) - 7
  AND d.hospital_id <> (SELECT min(hospital_id) FROM clinical.departments);
-- What: removes the week's diagnoses.
-- Why:  as above.
DELETE FROM clinical.diagnoses  WHERE encounter_id IN (SELECT encounter_id FROM last_week);
-- What: removes the week's procedures.
-- Why:  as above.
DELETE FROM clinical.procedures WHERE encounter_id IN (SELECT encounter_id FROM last_week);
-- What: removes the week's bills.
-- Why:  as above.
DELETE FROM clinical.billing    WHERE encounter_id IN (SELECT encounter_id FROM last_week);
-- What: removes the week's visits.
-- Why:  as above.
DELETE FROM clinical.encounters WHERE encounter_id IN (SELECT encounter_id FROM last_week);
\endif
