-- =====================================================================================
-- File:    findings/field_reliability/_signal_test.sql
-- Purpose: The shared "no signal" statistics, used by every field_reliability_<table>.sql file.
--          Not run on its own: each table file first creates a temporary view called
--          tested_pairs (check_id, pair, group_value, category_value), then includes this file
--          with \ir _signal_test.sql.
-- Access:  Read-only. Only SELECTs from the temporary view; nothing in the database is changed.
-- Run:     included by the table files, e.g. ./scripts/psql.sh findings/field_reliability/field_reliability_patients.sql
-- Method:  crosstab of field A (groups) against field B (categories). For each cell, the group's
--          share of category B is compared with B's overall share. Cramer's V (0 = no link,
--          1 = one field fully decides the other) comes from the chi-square statistic:
--          V = sqrt(chi-square / (rows * (min(groups, categories) - 1))).
--          "No signal" = V below 0.05 AND every group within 3 percentage points of the overall share.
--          "Not testable" = one side has a single value, so V can't be computed.
-- =====================================================================================

-- What: for every pair under test, the crosstab statistics and the verdict from the rule above.
-- Why:  one line per pair says whether the two fields carry information about each other.
WITH
-- What: the observed count in each crosstab cell.
-- Why:  the "O" in chi-square.
cells AS (
    SELECT check_id, group_value, category_value, count(*) AS observed
    FROM tested_pairs
    GROUP BY check_id, group_value, category_value
),
-- What: row totals (per group), column totals (per category) and the grand total, per pair.
-- Why:  needed for each cell's expected count and for the shares.
group_totals    AS (SELECT check_id, group_value,    sum(observed) AS group_n    FROM cells GROUP BY 1, 2),
category_totals AS (SELECT check_id, category_value, sum(observed) AS category_n FROM cells GROUP BY 1, 2),
pair_totals     AS (SELECT check_id, sum(observed) AS total_n FROM cells GROUP BY 1),
-- What: every group x category cell (including empty ones, counted as 0) with observed and expected
--       counts; expected = group total x category total / grand total.
-- Why:  chi-square must include empty cells, which a plain GROUP BY would leave out.
grid AS (
    SELECT g.check_id, g.group_value, c.category_value,
           g.group_n, c.category_n, t.total_n,
           coalesce(x.observed, 0)                       AS observed,
           g.group_n::numeric * c.category_n / t.total_n AS expected
    FROM group_totals g
    JOIN category_totals c ON c.check_id = g.check_id
    JOIN pair_totals t     ON t.check_id = g.check_id
    LEFT JOIN cells x      ON x.check_id = g.check_id
                          AND x.group_value = g.group_value
                          AND x.category_value = c.category_value
),
-- What: per pair, chi-square (sum of (observed - expected)^2 / expected) and the largest gap between
--       a group's share of a category and that category's overall share, in percentage points.
-- Why:  the two numbers the "no signal" rule uses.
stats AS (
    SELECT check_id,
           max(total_n)                                                        AS rows_tested,
           count(DISTINCT group_value)                                         AS groups,
           count(DISTINCT category_value)                                      AS categories,
           sum((observed - expected) ^ 2 / expected)                           AS chi_square,
           max(abs(100.0 * observed / group_n - 100.0 * category_n / total_n)) AS max_deviation_pp
    FROM grid
    GROUP BY check_id
),
-- What: per pair, Cramer's V from chi-square (blank when one side has a single value).
-- Why:  computed once here, then rounded for display and compared with 0.05 for the verdict.
scored AS (
    SELECT s.*,
           sqrt(s.chi_square / (s.rows_tested * nullif(least(s.groups, s.categories) - 1, 0))) AS cramers_v
    FROM stats s
)
SELECT s.check_id,
       p.pair,
       s.rows_tested,
       s.groups,
       s.categories,
       round(s.chi_square, 1)                                                          AS chi_square,
       round(s.cramers_v, 4)                                                           AS cramers_v,
       round(s.max_deviation_pp, 2)                                                    AS max_deviation_pp,
       CASE WHEN least(s.groups, s.categories) < 2
            THEN 'not testable (one side has a single value)'
            WHEN s.cramers_v < 0.05
             AND s.max_deviation_pp <= 3
            THEN 'no signal (unreliable)'
            ELSE 'signal' END                                                          AS verdict
FROM scored s
JOIN (SELECT DISTINCT check_id, pair FROM tested_pairs) p ON p.check_id = s.check_id
ORDER BY s.check_id;
