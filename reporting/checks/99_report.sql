-- =====================================================================================
-- File:    reporting/checks/99_report.sql
-- Purpose: Judges every verification check (PASS / FAIL) and prints the table.
-- Access:  Read-only (temporary tables only).
-- Run:     through reporting/checks/verify_all.sql (needs every area file before it).
-- =====================================================================================

-- What: one row per check with its expected value at this scale, the actual value and PASS / FAIL.
--       Expected = the stored value, times the scale where the check grows with the data.
-- Why:  one rule for every check, stated once; the build is accepted only if every row says PASS.
SELECT r.check_id,
       r.check_description,
       CASE WHEN NOT s.is_whole THEN 'n/a (unknown scale)'
            WHEN r.actual = CASE WHEN r.scales THEN r.expected_value * s.factor ELSE r.expected_value END
                 THEN 'PASS'
            ELSE 'FAIL' END                                                              AS result,
       s.factor || 'x'                                                                   AS scale,
       CASE WHEN r.scales THEN r.expected_value * s.factor ELSE r.expected_value END     AS expected,
       r.actual,
       r.detail,
       r.source
FROM verify_results r
CROSS JOIN verify_scale s
ORDER BY r.check_id;
