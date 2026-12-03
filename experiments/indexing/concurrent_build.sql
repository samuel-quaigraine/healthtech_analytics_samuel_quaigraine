-- =====================================================================================
-- File:    experiments/indexing/concurrent_build.sql
-- Purpose: Rebuild the experiment's largest index (diagnoses_encounter_idx) with CREATE INDEX
--          CONCURRENTLY and time it, to compare with the normal build time in setup_output.txt.
-- Access:  Writes only to the experiment schema clinical_indexed (drops and recreates one index there).
--          Never touches clinical.
-- Run:     DB=healthtech_12x ./scripts/psql.sh experiments/indexing/concurrent_build.sql \
--            > experiments/indexing/results/12x/concurrent_build_output.txt
-- Why it matters: a normal CREATE INDEX blocks every INSERT, UPDATE and DELETE on the table until it
--          finishes; on the live clinical system that means bedside writes wait. CONCURRENTLY lets
--          writes continue but scans the table twice and takes longer, can't run inside a transaction,
--          and leaves an invalid index behind if it fails. This measures the time cost of the safe way.
-- =====================================================================================

\timing on

-- What: removes the index built normally by indexing_setup.sql.
-- Why:  so it can be rebuilt the "live-safe" way and timed.
DROP INDEX clinical_indexed.diagnoses_encounter_idx;

-- What: rebuilds the same index without blocking writes (CONCURRENTLY).
-- Why:  this is how an index would have to be added to a live clinical system; its build time is the
--       comparison point.
CREATE INDEX CONCURRENTLY diagnoses_encounter_idx
    ON clinical_indexed.diagnoses (encounter_id) INCLUDE (icd10_code, icd10_description);

\timing off

-- What: confirms the rebuilt index is valid and ready to use.
-- Why:  a failed concurrent build leaves an INVALID index behind; this proves it didn't.
SELECT c.relname AS index_name, i.indisvalid AS valid, i.indisready AS ready
FROM pg_index i
JOIN pg_class c ON c.oid = i.indexrelid
WHERE c.relname = 'diagnoses_encounter_idx';
