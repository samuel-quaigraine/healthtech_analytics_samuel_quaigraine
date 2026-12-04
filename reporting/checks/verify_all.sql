-- =====================================================================================
-- File:    reporting/checks/verify_all.sql
-- Purpose: Proves the reporting layer was loaded correctly: every count is compared with the finding it
--          comes from, and every visit, patient, diagnosis, procedure and amount of money in clinical is
--          accounted for (in the reporting tables or in the quality log). Runs the area files in order.
-- Access:  Read-only (SELECT on clinical and reporting); creates only temporary tables, which vanish at
--          the end of the session.
-- Run:     DB=healthtech_1x ./scripts/psql.sh reporting/checks/verify_all.sql > reporting/results/1x/verify_load.txt
--          Exits non-zero if any judged check says FAIL (the gate at the end of 99_report.sql).
-- Rules:   Each area file (01-05 the layer, 06 the pre-computed tables) adds its checks to the temporary
--          table verify_results; 99_report.sql judges them all the same way. Expected values are the 1x findings; at 4x and 12x they are multiplied
--          by the scale (visits / 138,688), because scale_up.py copies every patient, visit and child row
--          N times, so every count scales exactly (SCL-10). Providers, specialties, departments and codes
--          are not copied, so their checks keep the 1x value. Checks marked "R" reconcile with clinical.
-- =====================================================================================

\set ON_ERROR_STOP 1
\ir 00_setup.sql
\ir 01_visits.sql
\ir 02_provider_history.sql
\ir 03_patients.sql
\ir 04_codes.sql
\ir 05_money.sql
\ir 06_aggregates.sql
\ir 99_report.sql
