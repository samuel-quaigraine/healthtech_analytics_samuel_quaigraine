-- =====================================================================================
-- File:    reporting/load/01_load_lookups.sql
-- Purpose: Fills the small lookup dimensions: dates, specialties, departments, diagnosis and
--          procedure codes.
-- Access:  READS clinical (SELECT only); WRITES the reporting dimensions.
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- Design:  ADR 0001, ADR 0002; cleaning rules R-02 (ICD-10 dot), R-12 ("Not recorded" department).
-- =====================================================================================

-- What: one row per day from 1 January of the first admission year to 31 December of the last
--       admission or discharge year.
-- Why:  every admission and discharge date must find its day (the fact's date keys point here).
INSERT INTO reporting.dim_date (date_key, full_date, year, quarter, month, month_name, year_month,
                                day_of_week, is_weekend)
SELECT to_char(d, 'YYYYMMDD')::integer,
       d::date,
       extract(year    FROM d),
       extract(quarter FROM d),
       extract(month   FROM d),
       to_char(d, 'FMMonth'),
       to_char(d, 'YYYY-MM'),
       extract(isodow  FROM d),
       extract(isodow  FROM d) IN (6, 7)
FROM generate_series(
         (SELECT date_trunc('year', min(admission_date)) FROM clinical.encounters),
         (SELECT date_trunc('year', greatest(max(admission_date), max(discharge_date)))
                 + interval '1 year - 1 day' FROM clinical.encounters),
         interval '1 day') AS g(d);

-- What: one row per specialty, copied from clinical.specialties.
-- Why:  the specialty every visit is reported under (clean: SPE-01..06).
INSERT INTO reporting.dim_specialty (specialty_id, specialty_name)
SELECT specialty_id, specialty_name
FROM clinical.specialties;

-- What: the "Not recorded" department, key -1.
-- Why:  visits before 2025-07-01 have no department (ENC-03); they point here instead of being dropped (R-12).
INSERT INTO reporting.dim_department (department_key, department_id, department_name, hospital_id,
                                      hospital_name, specialty_key)
VALUES (-1, NULL, 'Not recorded', NULL, NULL, NULL);

-- What: one row per department with its hospital and the specialty of the same name.
-- Why:  from July 2025 the department is where the visit happened, and its specialty is the first
--       source of "specialty at the time" (SPA-10). Names match exactly for all 33 departments.
INSERT INTO reporting.dim_department (department_id, department_name, hospital_id, hospital_name, specialty_key)
SELECT d.department_id, d.department_name, d.hospital_id, d.hospital_name, s.specialty_key
FROM clinical.departments d
LEFT JOIN reporting.dim_specialty s ON s.specialty_name = d.department_name;

-- What: one row per condition, with the ICD-10 dot restored (I639 -> I63.9) and its description.
-- Why:  37 stored spellings cover 20 conditions (DIA-01, DIA-02); after the fix each code has exactly
--       one description (DIA-03). If a code ever had two, the UNIQUE key would stop the load.
INSERT INTO reporting.dim_diagnosis (icd10_code, icd10_description)
SELECT DISTINCT
       CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
            THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
            ELSE icd10_code END,
       icd10_description
FROM clinical.diagnoses;

-- What: one row per procedure code and its description.
-- Why:  the treatment side of Q2 (each code has one description: PRC-01).
INSERT INTO reporting.dim_procedure (cpt_code, cpt_description)
SELECT DISTINCT cpt_code, cpt_description
FROM clinical.procedures;
