-- =====================================================================================
-- File:    reporting/refresh/tests/fingerprint.sql
-- Purpose: Prints one short "fingerprint" per reporting table: a hash (md5) of all its rows, ignoring
--          which run loaded them. Two runs that leave the same data give the same fingerprints.
-- Access:  Read-only.
-- Run:     DB=healthtech_1x ./scripts/psql.sh reporting/refresh/tests/fingerprint.sql
-- Design:  ADR 0005 (idempotence): a refresh on unchanged data must not change any fingerprint.
-- =====================================================================================

-- What: stops with an error if fact_encounter's columns differ from the list below (loaded_run_id aside).
-- Why:  the list is written out by hand; a column added to the table must be added here too, or the
--       fingerprint would silently ignore it.
SELECT ('fingerprint.sql: fact_encounter column list is out of date: ' || string_agg(column_name, ', '))::integer
FROM information_schema.columns
WHERE table_schema = 'reporting' AND table_name = 'fact_encounter' AND column_name <> 'loaded_run_id'
  AND column_name NOT IN ('encounter_id', 'admission_date_key', 'discharge_date_key', 'patient_key',
                          'provider_key', 'department_key', 'specialty_key', 'visit_type', 'admission_date',
                          'discharge_date', 'length_of_stay_days', 'discharge_disposition', 'admission_source',
                          'source_patient_id', 'visit_specialty_id', 'specialty_source', 'charged_amount',
                          'collected_amount', 'bill_count', 'is_empty_visit', 'is_open', 'dates_reversed',
                          'after_recorded_death', 'repeated_death', 'overlaps_previous', 'specialty_differs',
                          'unknown_patient', 'unknown_provider', 'has_overpaid_bill')
HAVING count(*) > 0;

-- What: one row per table: its row count and an md5 hash of its rows in a fixed order, leaving out the
--       columns that only say which run wrote the row (loaded_run_id, run_id, log_id).
-- Why:  equal fingerprints before and after a refresh prove the refresh changed nothing it shouldn't.
SELECT 'fact_encounter' AS table_name, count(*) AS row_count,
       md5(string_agg(row(f.*)::text, '|' ORDER BY f.encounter_id)) AS fingerprint
FROM (SELECT encounter_id, admission_date_key, discharge_date_key, patient_key, provider_key, department_key,
             specialty_key, visit_type, admission_date, discharge_date, length_of_stay_days, discharge_disposition,
             admission_source, source_patient_id, visit_specialty_id, specialty_source, charged_amount,
             collected_amount, bill_count, is_empty_visit, is_open, dates_reversed, after_recorded_death,
             repeated_death, overlaps_previous, specialty_differs, unknown_patient, unknown_provider,
             has_overpaid_bill
      FROM reporting.fact_encounter) f
UNION ALL
SELECT 'bridge_encounter_diagnosis', count(*),
       md5(string_agg(row(b.*)::text, '|' ORDER BY b.encounter_id, b.diagnosis_key))
FROM reporting.bridge_encounter_diagnosis b
UNION ALL
SELECT 'bridge_encounter_procedure', count(*),
       md5(string_agg(row(b.*)::text, '|' ORDER BY b.encounter_id, b.procedure_key))
FROM reporting.bridge_encounter_procedure b
UNION ALL
SELECT 'dim_patient', count(*), md5(string_agg(row(p.*)::text, '|' ORDER BY p.patient_key))
FROM reporting.dim_patient p
UNION ALL
SELECT 'dim_provider', count(*), md5(string_agg(row(p.*)::text, '|' ORDER BY p.provider_key))
FROM reporting.dim_provider p
UNION ALL
SELECT 'dim_date', count(*), md5(string_agg(row(d.*)::text, '|' ORDER BY d.date_key))
FROM reporting.dim_date d
UNION ALL
SELECT 'dim_specialty', count(*), md5(string_agg(row(s.*)::text, '|' ORDER BY s.specialty_key))
FROM reporting.dim_specialty s
UNION ALL
SELECT 'dim_department', count(*), md5(string_agg(row(d.*)::text, '|' ORDER BY d.department_key))
FROM reporting.dim_department d
UNION ALL
SELECT 'dim_diagnosis', count(*), md5(string_agg(row(g.*)::text, '|' ORDER BY g.diagnosis_key))
FROM reporting.dim_diagnosis g
UNION ALL
SELECT 'dim_procedure', count(*), md5(string_agg(row(c.*)::text, '|' ORDER BY c.procedure_key))
FROM reporting.dim_procedure c
UNION ALL
SELECT 'quality_log (without run ids)', count(*),
       md5(string_agg(source_table || source_id || rule_id || finding_id || action || coalesce(detail, '')
                      || coalesce(charge_amount::text, '') || coalesce(paid_amount::text, ''), '|'
                      ORDER BY source_table, source_id, rule_id))
FROM reporting.quality_log
UNION ALL
SELECT 'patient_merge_log', count(*),
       md5(string_agg(source_patient_id || '>' || master_patient_id, '|' ORDER BY source_patient_id))
FROM reporting.patient_merge_log
ORDER BY table_name;
