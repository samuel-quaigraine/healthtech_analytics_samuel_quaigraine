-- =====================================================================================
-- File:    findings/_data_bounds.sql
-- Purpose: Names, once, the fixed dates and ID-block boundaries that several findings files use.
-- Access:  Read-only. Sets psql variables only; runs no query and changes nothing.
-- Run:     Not run on its own. Other files include it with \ir ../_data_bounds.sql, then use
--          :'upgrade_date' (a quoted value) or :encounter_block_start (a bare number).
-- Note:    run_all_checks.sh never runs it on its own: it only runs <area>_*.sql files inside each area folder.
-- =====================================================================================

-- What: the day the clinical system started recording a department on each visit.
-- Why:  every visit before it has a blank department and every visit from it has one (ENC-03, ENC-04).
\set upgrade_date '2025-07-01'

-- What: the first day of the extract's last month (its last admission is 2026-08-31).
-- Why:  visits admitted in the last month can still be open at the extract date, so ENC-08 only counts
--       open visits admitted before it.
\set last_month_start '2026-08-01'

-- What: the earliest birth date treated as plausible.
-- Why:  an earlier date would make a patient over 126 years old at the end of the data (PAT-08).
\set earliest_plausible_birth '1900-01-01'

-- What: the first patient ID of the second import block.
-- Why:  patients from this ID on hold the copies of earlier patients (PAT-01, PAT-14).
\set patient_block_start 740001

-- What: the first and last patient IDs of the original extract.
-- Why:  SCL-07 checks that the orphan patient IDs on visits (999xxx) stay outside this range in every copy.
\set patient_first 700001
\set patient_last 740520

-- What: the first encounter ID of the block that holds the empty duplicate visits.
-- Why:  ENC-20, REL-04 and REL-12 compare visits inside and outside this block.
\set encounter_block_start 1135001

-- What: the first and last encounter IDs of the original extract.
-- Why:  SCL-08 checks that the orphan bills' encounter IDs (2000451-2099463) stay outside this range in
--       every copy.
\set encounter_first 1000001
\set encounter_last 1138727

-- What: the ID offsets scripts/scale_up.py adds to each copy (PATIENT_STEP and ROW_STEP there).
-- Why:  "ID modulo the step" gives a row's ID within its own copy, so the block checks work per copy.
\set patient_step 1000000
\set row_step 10000000
