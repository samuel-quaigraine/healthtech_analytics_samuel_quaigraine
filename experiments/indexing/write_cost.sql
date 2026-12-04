-- =====================================================================================
-- File:    experiments/indexing/write_cost.sql
-- Purpose: Measure what the extra indexes cost on every write: insert the same batch of 10,000 new
--          visits (with their diagnoses, procedures and bills) into clinical_plain (primary keys only,
--          like clinical) and into clinical_indexed (primary keys + the experiment's indexes).
-- Access:  Writes only to the two experiment schemas, inside transactions that are ROLLED BACK, so both
--          copies end unchanged. Reads clinical to build the batch; never writes to it.
-- Run:     DB=healthtech_4x ./scripts/psql.sh experiments/indexing/write_cost.sql \
--            > experiments/indexing/results/4x/write_cost_output.txt
--          (needs indexing_setup.sql first)
-- Method:  the batch is staged in temporary tables first, so the timed statements only insert. Each
--          insert of the whole batch is one statement (a chain of four INSERTs), so it gets one timing.
--          Three rounds, alternating plain and indexed so background noise hits both equally.
-- =====================================================================================

-- What: limits unqualified names to temporary tables (only the batch tables are unqualified).
-- Why:  this session writes; with clinical off the search path, no unqualified name can ever reach it. Every
--       real table below is named with its schema (clinical_plain or clinical_indexed; clinical is only read).
SET search_path TO pg_temp;

-- What: picks the first 10,000 existing visits whose ID leaves remainder 7 when divided by 50, and gives them new IDs
--       (+500,000,000, far above any existing ID at any scale). At 4x and 12x these come from the first copies,
--       so both scales insert the identical batch.
-- Why:  a realistic batch of new visits: the same shape as real ones, never colliding with existing rows.
CREATE TEMP TABLE batch_encounters AS
SELECT encounter_id + 500000000 AS encounter_id, patient_id, provider_id, department_id, visit_type,
       admission_date, discharge_date, admission_source, discharge_disposition, specialty_id
FROM clinical.encounters
WHERE encounter_id % 50 = 7
ORDER BY encounter_id
LIMIT 10000;

-- What: the diagnoses, procedures and bills of those visits, with new IDs pointing at the new visit IDs.
-- Why:  a new visit arrives with its children; every one of them updates indexes too.
CREATE TEMP TABLE batch_diagnoses AS
SELECT d.diagnosis_id + 500000000 AS diagnosis_id, d.encounter_id + 500000000 AS encounter_id,
       d.icd10_code, d.icd10_description, d.is_primary, d.diagnosed_at
FROM clinical.diagnoses d
WHERE d.encounter_id + 500000000 IN (SELECT encounter_id FROM batch_encounters);

CREATE TEMP TABLE batch_procedures AS
SELECT p.procedure_id + 500000000 AS procedure_id, p.encounter_id + 500000000 AS encounter_id,
       p.cpt_code, p.cpt_description, p.performed_at, p.provider_id
FROM clinical.procedures p
WHERE p.encounter_id + 500000000 IN (SELECT encounter_id FROM batch_encounters);

CREATE TEMP TABLE batch_billing AS
SELECT b.billing_id + 500000000 AS billing_id, b.encounter_id + 500000000 AS encounter_id,
       b.charge_amount, b.payer_type, b.billed_at, b.paid_amount, b.payment_status
FROM clinical.billing b
WHERE b.encounter_id + 500000000 IN (SELECT encounter_id FROM batch_encounters);

-- What: the size of the batch.
-- Why:  the README reports how many rows each timed insert writes.
SELECT (SELECT count(*) FROM batch_encounters) AS encounters,
       (SELECT count(*) FROM batch_diagnoses)  AS diagnoses,
       (SELECT count(*) FROM batch_procedures) AS procedures,
       (SELECT count(*) FROM batch_billing)    AS bills;

\timing on

-- Round 1 -----------------------------------------------------------------------------
\echo 'round 1 plain'
BEGIN;
-- What: inserts the whole batch into the copy WITHOUT the extra indexes, as one statement.
-- Why:  the baseline write cost (only the primary keys are maintained, as in clinical).
WITH e AS (INSERT INTO clinical_plain.encounters SELECT * FROM batch_encounters RETURNING 1),
     d AS (INSERT INTO clinical_plain.diagnoses  SELECT * FROM batch_diagnoses  RETURNING 1),
     p AS (INSERT INTO clinical_plain.procedures SELECT * FROM batch_procedures RETURNING 1),
     b AS (INSERT INTO clinical_plain.billing    SELECT * FROM batch_billing    RETURNING 1)
SELECT (SELECT count(*) FROM e) + (SELECT count(*) FROM d) + (SELECT count(*) FROM p) + (SELECT count(*) FROM b) AS rows_inserted;
ROLLBACK;

\echo 'round 1 indexed'
BEGIN;
-- What: inserts the same batch into the copy WITH the extra indexes, as one statement.
-- Why:  the difference from the plain insert is the cost of maintaining the extra indexes.
WITH e AS (INSERT INTO clinical_indexed.encounters SELECT * FROM batch_encounters RETURNING 1),
     d AS (INSERT INTO clinical_indexed.diagnoses  SELECT * FROM batch_diagnoses  RETURNING 1),
     p AS (INSERT INTO clinical_indexed.procedures SELECT * FROM batch_procedures RETURNING 1),
     b AS (INSERT INTO clinical_indexed.billing    SELECT * FROM batch_billing    RETURNING 1)
SELECT (SELECT count(*) FROM e) + (SELECT count(*) FROM d) + (SELECT count(*) FROM p) + (SELECT count(*) FROM b) AS rows_inserted;
ROLLBACK;

-- Round 2 -----------------------------------------------------------------------------
\echo 'round 2 indexed'
BEGIN;
-- What: round 2, indexed first this time (the order alternates to share any background noise).
-- Why:  as round 1.
WITH e AS (INSERT INTO clinical_indexed.encounters SELECT * FROM batch_encounters RETURNING 1),
     d AS (INSERT INTO clinical_indexed.diagnoses  SELECT * FROM batch_diagnoses  RETURNING 1),
     p AS (INSERT INTO clinical_indexed.procedures SELECT * FROM batch_procedures RETURNING 1),
     b AS (INSERT INTO clinical_indexed.billing    SELECT * FROM batch_billing    RETURNING 1)
SELECT (SELECT count(*) FROM e) + (SELECT count(*) FROM d) + (SELECT count(*) FROM p) + (SELECT count(*) FROM b) AS rows_inserted;
ROLLBACK;

\echo 'round 2 plain'
BEGIN;
-- What: round 2, plain.
-- Why:  as round 1.
WITH e AS (INSERT INTO clinical_plain.encounters SELECT * FROM batch_encounters RETURNING 1),
     d AS (INSERT INTO clinical_plain.diagnoses  SELECT * FROM batch_diagnoses  RETURNING 1),
     p AS (INSERT INTO clinical_plain.procedures SELECT * FROM batch_procedures RETURNING 1),
     b AS (INSERT INTO clinical_plain.billing    SELECT * FROM batch_billing    RETURNING 1)
SELECT (SELECT count(*) FROM e) + (SELECT count(*) FROM d) + (SELECT count(*) FROM p) + (SELECT count(*) FROM b) AS rows_inserted;
ROLLBACK;

-- Round 3 -----------------------------------------------------------------------------
\echo 'round 3 plain'
BEGIN;
-- What: round 3, plain.
-- Why:  as round 1.
WITH e AS (INSERT INTO clinical_plain.encounters SELECT * FROM batch_encounters RETURNING 1),
     d AS (INSERT INTO clinical_plain.diagnoses  SELECT * FROM batch_diagnoses  RETURNING 1),
     p AS (INSERT INTO clinical_plain.procedures SELECT * FROM batch_procedures RETURNING 1),
     b AS (INSERT INTO clinical_plain.billing    SELECT * FROM batch_billing    RETURNING 1)
SELECT (SELECT count(*) FROM e) + (SELECT count(*) FROM d) + (SELECT count(*) FROM p) + (SELECT count(*) FROM b) AS rows_inserted;
ROLLBACK;

\echo 'round 3 indexed'
BEGIN;
-- What: round 3, indexed.
-- Why:  as round 1.
WITH e AS (INSERT INTO clinical_indexed.encounters SELECT * FROM batch_encounters RETURNING 1),
     d AS (INSERT INTO clinical_indexed.diagnoses  SELECT * FROM batch_diagnoses  RETURNING 1),
     p AS (INSERT INTO clinical_indexed.procedures SELECT * FROM batch_procedures RETURNING 1),
     b AS (INSERT INTO clinical_indexed.billing    SELECT * FROM batch_billing    RETURNING 1)
SELECT (SELECT count(*) FROM e) + (SELECT count(*) FROM d) + (SELECT count(*) FROM p) + (SELECT count(*) FROM b) AS rows_inserted;
ROLLBACK;
