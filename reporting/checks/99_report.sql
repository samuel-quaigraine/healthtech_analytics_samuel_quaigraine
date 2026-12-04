-- =====================================================================================
-- File:    reporting/checks/99_report.sql
-- Purpose: Judges every verification check (PASS / FAIL) and prints the table.
-- Access:  Read-only (temporary tables only).
-- Run:     through reporting/checks/verify_all.sql (needs every area file before it).
--          Stops with an error (non-zero exit) if any judged check says FAIL.
-- Rules:   'self' checks compare with clinical itself, so they are judged on any database, including a
--          test copy with changed data. 'fixed' and 'scaled' checks compare with the 1x findings, so they
--          are judged only when the database is a whole multiple of the sample (1x, 4x, 12x).
-- =====================================================================================

-- What: one row per check with its expected value at this scale, the actual value and PASS / FAIL.
-- Why:  one rule for every check, stated once; the build is accepted only if every judged row says PASS.
\set QUIET on
CREATE TEMP TABLE verify_judged AS
SELECT r.check_id,
       r.check_description,
       CASE WHEN r.kind <> 'self' AND NOT s.is_whole THEN 'n/a (not a 1x multiple)'
            WHEN r.actual = CASE WHEN r.kind = 'scaled' THEN r.expected_value * s.factor
                                 ELSE r.expected_value END
                 THEN 'PASS'
            ELSE 'FAIL' END                                                              AS result,
       CASE WHEN s.is_whole THEN s.factor || 'x' ELSE 'other' END                        AS scale,
       CASE WHEN r.kind = 'scaled' AND s.is_whole THEN r.expected_value * s.factor
            WHEN r.kind = 'scaled'                THEN NULL
            ELSE r.expected_value END                                                    AS expected,
       r.actual,
       r.detail,
       r.source
FROM verify_results r
CROSS JOIN verify_scale s;
\set QUIET off

-- What: prints the judged checks, one row each.
-- Why:  the table saved as reporting/results/<scale>/verify_load.txt.
SELECT * FROM verify_judged ORDER BY check_id;

-- What: counts the checks judged FAIL, and whether there are any, into psql variables.
-- Why:  the gate below needs them (psql's \if only accepts true / false).
SELECT count(*) FILTER (WHERE result = 'FAIL')     AS failed_checks,
       count(*) FILTER (WHERE result = 'FAIL') > 0 AS any_failed
FROM verify_judged \gset

-- What: stops with an error (non-zero exit, through ON_ERROR_STOP) if any check failed; the cast of a
--       text to integer is the deliberate error.
-- Why:  a failed reconciliation must stop whoever runs it, not just print a FAIL row.
\if :any_failed
\echo 'RECONCILIATION FAILED:' :failed_checks 'check(s) say FAIL; see the table above.'
SELECT 'reconciliation failed'::integer;
\endif
