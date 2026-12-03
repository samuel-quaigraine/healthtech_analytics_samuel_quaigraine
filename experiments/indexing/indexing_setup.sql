-- =====================================================================================
-- File:    experiments/indexing/indexing_setup.sql
-- Purpose: Build two copies of the clinical schema for the indexing experiment: clinical_plain (the
--          tables and primary keys only, i.e. exactly what clinical has) and clinical_indexed (the
--          same plus the indexes the baseline plans suggest). Records build times and sizes.
-- Access:  WRITES, but only to the two experiment schemas, which it drops and rebuilds. Reads clinical,
--          never changes it: no DDL, no index, no row is ever written to clinical.
-- Run:     DB=healthtech_4x ./scripts/psql.sh experiments/indexing/indexing_setup.sql \
--            > experiments/indexing/results/4x/setup_output.txt
--          (and the same with healthtech_12x / results/12x)
-- Index choice: from benchmarks/results.md. Column order follows the course rule: columns compared with
--          "=" first, then columns used for a range or a sort. INCLUDE adds columns stored in the index
--          but not used to search it, so a query can be answered from the index alone ("index-only scan").
-- =====================================================================================

-- What: turns on timing so every CREATE prints how long it took.
-- Why:  the build times go into the README (indexes cost time to build, and block writes while building).
\timing on

-- What: removes any earlier copies, then creates the two empty experiment schemas.
-- Why:  makes the script safe to rerun; only the experiment schemas are dropped, never clinical.
DROP SCHEMA IF EXISTS clinical_plain CASCADE;
DROP SCHEMA IF EXISTS clinical_indexed CASCADE;
CREATE SCHEMA clinical_plain;
CREATE SCHEMA clinical_indexed;

-- -------------------------------------------------------------------------------------
-- clinical_plain: an exact copy (tables + primary keys), the "no new index" control for the write test
-- -------------------------------------------------------------------------------------

-- What: copies each clinical table, row for row.
-- Why:  the write-cost test inserts into copies, so clinical itself is never written to.
CREATE TABLE clinical_plain.specialties AS SELECT * FROM clinical.specialties;
CREATE TABLE clinical_plain.departments AS SELECT * FROM clinical.departments;
CREATE TABLE clinical_plain.providers   AS SELECT * FROM clinical.providers;
CREATE TABLE clinical_plain.patients    AS SELECT * FROM clinical.patients;
CREATE TABLE clinical_plain.encounters  AS SELECT * FROM clinical.encounters;
CREATE TABLE clinical_plain.diagnoses   AS SELECT * FROM clinical.diagnoses;
CREATE TABLE clinical_plain.procedures  AS SELECT * FROM clinical.procedures;
CREATE TABLE clinical_plain.billing     AS SELECT * FROM clinical.billing;

-- What: adds the same primary keys clinical has (CREATE TABLE AS doesn't copy them).
-- Why:  so clinical_plain behaves exactly like clinical: primary keys and nothing else.
ALTER TABLE clinical_plain.specialties ADD PRIMARY KEY (specialty_id);
ALTER TABLE clinical_plain.departments ADD PRIMARY KEY (department_id);
ALTER TABLE clinical_plain.providers   ADD PRIMARY KEY (provider_id);
ALTER TABLE clinical_plain.patients    ADD PRIMARY KEY (patient_id);
ALTER TABLE clinical_plain.encounters  ADD PRIMARY KEY (encounter_id);
ALTER TABLE clinical_plain.diagnoses   ADD PRIMARY KEY (diagnosis_id);
ALTER TABLE clinical_plain.procedures  ADD PRIMARY KEY (procedure_id);
ALTER TABLE clinical_plain.billing     ADD PRIMARY KEY (billing_id);

-- -------------------------------------------------------------------------------------
-- clinical_indexed: the same copy, plus the indexes the baseline plans suggest
-- -------------------------------------------------------------------------------------

-- What: copies each clinical table, row for row.
-- Why:  the indexes go on a copy only; clinical is never touched.
CREATE TABLE clinical_indexed.specialties AS SELECT * FROM clinical.specialties;
CREATE TABLE clinical_indexed.departments AS SELECT * FROM clinical.departments;
CREATE TABLE clinical_indexed.providers   AS SELECT * FROM clinical.providers;
CREATE TABLE clinical_indexed.patients    AS SELECT * FROM clinical.patients;
CREATE TABLE clinical_indexed.encounters  AS SELECT * FROM clinical.encounters;
CREATE TABLE clinical_indexed.diagnoses   AS SELECT * FROM clinical.diagnoses;
CREATE TABLE clinical_indexed.procedures  AS SELECT * FROM clinical.procedures;
CREATE TABLE clinical_indexed.billing     AS SELECT * FROM clinical.billing;

-- What: the same primary keys as clinical.
-- Why:  the indexed copy starts from exactly what clinical has, so any difference is the new indexes.
ALTER TABLE clinical_indexed.specialties ADD PRIMARY KEY (specialty_id);
ALTER TABLE clinical_indexed.departments ADD PRIMARY KEY (department_id);
ALTER TABLE clinical_indexed.providers   ADD PRIMARY KEY (provider_id);
ALTER TABLE clinical_indexed.patients    ADD PRIMARY KEY (patient_id);
ALTER TABLE clinical_indexed.encounters  ADD PRIMARY KEY (encounter_id);
ALTER TABLE clinical_indexed.diagnoses   ADD PRIMARY KEY (diagnosis_id);
ALTER TABLE clinical_indexed.procedures  ADD PRIMARY KEY (procedure_id);
ALTER TABLE clinical_indexed.billing     ADD PRIMARY KEY (billing_id);

-- What: index on encounters by patient, then admission date, carrying the encounter ID.
-- Why:  Q3's self-join looks up "this patient's visits admitted between discharge and discharge + 30":
--       patient is the "=" column (first), admission date the range (second). The plan showed it pairs
--       every visit of a patient and discards 4.6 million pairs at 12x.
CREATE INDEX encounters_patient_admission_idx
    ON clinical_indexed.encounters (patient_id, admission_date) INCLUDE (encounter_id);

-- What: index on diagnoses by visit, carrying the code and description.
-- Why:  Q2 joins diagnoses to procedures on the visit ("=" column); with the code and description
--       included, the join can read the index alone instead of the table.
CREATE INDEX diagnoses_encounter_idx
    ON clinical_indexed.diagnoses (encounter_id) INCLUDE (icd10_code, icd10_description);

-- What: index on procedures by visit, carrying the code and description.
-- Why:  the other side of Q2's join, for the same reason.
CREATE INDEX procedures_encounter_idx
    ON clinical_indexed.procedures (encounter_id) INCLUDE (cpt_code, cpt_description);

-- What: index on billing by visit, carrying the bill date and amounts.
-- Why:  Q4 joins every bill to its visit ("=" column) and needs only the date and the two amounts.
CREATE INDEX billing_encounter_idx
    ON clinical_indexed.billing (encounter_id) INCLUDE (billed_at, charge_amount, paid_amount);

-- What: index on encounters by provider.
-- Why:  "index the foreign keys", the usual first proposal: every question joins visits to providers.
CREATE INDEX encounters_provider_idx
    ON clinical_indexed.encounters (provider_id);

-- What: index on encounters by department.
-- Why:  the other foreign-key index the questions join on (department name gives the specialty).
CREATE INDEX encounters_department_idx
    ON clinical_indexed.encounters (department_id);

-- What: refreshes the statistics and the visibility map of every copied table (VACUUM ANALYZE).
-- Why:  the planner needs fresh statistics to consider the new indexes, and index-only scans need the
--       visibility map that VACUUM builds; a freshly copied table has neither.
VACUUM ANALYZE clinical_plain.specialties, clinical_plain.departments, clinical_plain.providers,
               clinical_plain.patients, clinical_plain.encounters, clinical_plain.diagnoses,
               clinical_plain.procedures, clinical_plain.billing;
VACUUM ANALYZE clinical_indexed.specialties, clinical_indexed.departments, clinical_indexed.providers,
               clinical_indexed.patients, clinical_indexed.encounters, clinical_indexed.diagnoses,
               clinical_indexed.procedures, clinical_indexed.billing;

\timing off

-- What: the size of every table and of every index in clinical_indexed, in MB.
-- Why:  the storage cost of the indexes, compared with the tables they serve.
SELECT c.relname                                   AS name,
       CASE c.relkind WHEN 'r' THEN 'table' ELSE 'index' END AS kind,
       coalesce(t.relname, c.relname)              AS on_table,
       round(pg_relation_size(c.oid) / 1048576.0, 1) AS size_mb
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
LEFT JOIN pg_index i ON i.indexrelid = c.oid
LEFT JOIN pg_class t ON t.oid = i.indrelid
WHERE n.nspname = 'clinical_indexed' AND c.relkind IN ('r', 'i')
ORDER BY on_table, kind DESC, name;

-- What: totals: tables, primary-key indexes, and the new indexes, in MB.
-- Why:  "how much bigger does the database get" in one line.
SELECT round(sum(pg_relation_size(c.oid)) FILTER (WHERE c.relkind = 'r') / 1048576.0, 1)                    AS tables_mb,
       round(sum(pg_relation_size(c.oid)) FILTER (WHERE c.relkind = 'i' AND c.relname LIKE '%pkey') / 1048576.0, 1) AS primary_keys_mb,
       round(sum(pg_relation_size(c.oid)) FILTER (WHERE c.relkind = 'i' AND c.relname NOT LIKE '%pkey') / 1048576.0, 1) AS new_indexes_mb,
       round(100.0 * sum(pg_relation_size(c.oid)) FILTER (WHERE c.relkind = 'i' AND c.relname NOT LIKE '%pkey')
             / sum(pg_relation_size(c.oid)) FILTER (WHERE c.relkind = 'r'), 1)                               AS new_indexes_pct_of_tables
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'clinical_indexed' AND c.relkind IN ('r', 'i');
