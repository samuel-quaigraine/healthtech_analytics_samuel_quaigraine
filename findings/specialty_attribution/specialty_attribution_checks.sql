-- =====================================================================================
-- File:    findings/specialty_attribution/specialty_attribution_checks.sql
-- Purpose: Which specialty should each visit be reported under? Compares the three sources
--          (visit specialty, provider's specialty, department's name), counts and locates their
--          disagreements, and shows what each choice does to the counts by specialty (SPA-01 to SPA-10).
-- Access:  Read-only against clinical. Creates only temporary tables (session-only, outside the
--          clinical schema), which vanish when the psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/specialty_attribution/specialty_attribution_checks.sql
-- Output:  findings/output/specialty_attribution_checks.txt (feeds specialty_attribution_findings.md)
-- Rules:   The department records where the visit took place (from 2025-07-01 only); department names
--          are specialty names. Movers and move dates are fitted as in provider_history_checks.sql.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: every visit with its three specialty sources side by side: the visit's own specialty, the
--       provider's (current) specialty, and the department's name where recorded (temporary table).
-- Why:  every comparison below reads this table.
CREATE TEMP TABLE visit_sources AS
SELECT e.encounter_id,
       e.provider_id,
       e.admission_date,
       e.department_id,
       d.hospital_id,
       vs.specialty_name                  AS visit_specialty,
       ps.specialty_name                  AS provider_specialty,
       d.department_name                  AS department_specialty,
       p.provider_id IS NOT NULL          AS provider_known
FROM encounters e
JOIN specialties vs      ON vs.specialty_id  = e.specialty_id
LEFT JOIN providers p    ON p.provider_id    = e.provider_id
LEFT JOIN specialties ps ON ps.specialty_id  = p.specialty_id
LEFT JOIN departments d  ON d.department_id  = e.department_id;

-- What: the movers with their old department's specialty and fitted move date (same method as
--       provider_history_checks.sql: the date with the fewest visits that don't fit one move).
-- Why:  before their move, movers practised their OLD department's specialty; needed for the
--       recommended attribution below.
CREATE TEMP TABLE mover_moves AS
WITH dept_visits AS (
    -- What: every visit with a recorded department, next to the provider's current department.
    -- Why:  a visit in a department other than the current one is the evidence of a move.
    SELECT e.provider_id, e.admission_date, e.department_id, p.department_id AS current_department_id
    FROM encounters e JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL
),
movers AS (
    -- What: providers with any visit outside their current department, with old and new department.
    -- Why:  only these providers have a move date to estimate.
    SELECT provider_id,
           min(current_department_id) AS new_department_id,
           min(department_id) FILTER (WHERE department_id <> current_department_id) AS old_department_id
    FROM dept_visits GROUP BY provider_id
    HAVING count(*) FILTER (WHERE department_id <> current_department_id) > 0
),
per_day AS (
    -- What: per mover and day: visits not in the old department, and visits not in the new one.
    -- Why:  the two kinds of misfit, depending on which side of the move date the day falls.
    SELECT v.provider_id, v.admission_date,
           count(*) FILTER (WHERE v.department_id <> m.old_department_id) AS not_old,
           count(*) FILTER (WHERE v.department_id <> m.new_department_id) AS not_new
    FROM dept_visits v JOIN movers m ON m.provider_id = v.provider_id
    GROUP BY v.provider_id, v.admission_date
),
running AS (
    -- What: for each candidate day, misfits before it (not in old) plus misfits from it on (not in new).
    -- Why:  running totals over the days in order give every candidate's misfits in one pass.
    SELECT provider_id, admission_date,
           coalesce(sum(not_old) OVER (PARTITION BY provider_id ORDER BY admission_date
                                       ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)
         + sum(not_new) OVER (PARTITION BY provider_id ORDER BY admission_date
                              ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING) AS misfits
    FROM per_day
),
best AS (
    -- What: per mover, the candidate day with the fewest misfits (the earliest on a tie).
    -- Why:  that day is the estimated move date, as in provider_history_checks.sql.
    SELECT DISTINCT ON (provider_id) provider_id, admission_date AS move_date
    FROM running ORDER BY provider_id, misfits, admission_date
)
SELECT m.provider_id, b.move_date, o.department_name AS old_specialty
FROM movers m
JOIN best b        ON b.provider_id   = m.provider_id
JOIN departments o ON o.department_id = m.old_department_id;

-- What: each visit's specialty under the RECOMMENDED rule: the department's specialty where recorded
--       (from 2025-07-01); otherwise the provider's specialty at the time (a mover's old specialty
--       before their move, else the provider's specialty); for unknown providers, the visit specialty.
-- Why:  the attribution that reflects where the provider worked at the time; compared with the other
--       two choices in the impact table.
CREATE TEMP TABLE visit_recommended AS
SELECT vs.*,
       CASE WHEN vs.department_specialty IS NOT NULL THEN vs.department_specialty
            WHEN mm.provider_id IS NOT NULL AND vs.admission_date < mm.move_date THEN mm.old_specialty
            WHEN vs.provider_known THEN vs.provider_specialty
            ELSE vs.visit_specialty END AS recommended_specialty
FROM visit_sources vs
LEFT JOIN mover_moves mm ON mm.provider_id = vs.provider_id;

-- -------------------------------------------------------------------------------------
-- Result 1: summary
-- -------------------------------------------------------------------------------------

-- What: runs every specialty attribution check, one summary row each.
-- Why:  the counts behind the recommendation.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts visits whose own specialty differs from their provider's specialty.
    -- Why:  same count as ENC-16; the first of the two disagreements to explain.
    SELECT 'SPA-01' AS check_id,
           'Visit specialty differs from the provider''s specialty' AS check_description,
           count(*) FILTER (WHERE provider_known AND visit_specialty <> provider_specialty) AS rows_found
    FROM visit_sources

    UNION ALL
    -- What: counts providers with at least one SPA-01 disagreement.
    -- Why:  many providers with a few each = scattered noise; few providers with many = a cluster.
    SELECT 'SPA-02', 'Providers with at least one SPA-01 disagreement',
           count(DISTINCT provider_id) FILTER (WHERE provider_known AND visit_specialty <> provider_specialty)
    FROM visit_sources

    UNION ALL
    -- What: the largest number of SPA-01 disagreements for any single provider.
    -- Why:  tests whether one provider accounts for many of them.
    SELECT 'SPA-03', 'Most SPA-01 disagreements for any one provider',
           max(n)
    FROM (SELECT provider_id, count(*) AS n FROM visit_sources
          WHERE provider_known AND visit_specialty <> provider_specialty
          GROUP BY provider_id) x

    UNION ALL
    -- What: counts months where the SPA-01 rate is more than double the overall rate.
    -- Why:  tests whether the disagreements cluster in time. Same coarse cut as REL-14: a month at double
    --       the average is a cluster anyone would notice, while ordinary month-to-month variation stays below it.
    SELECT 'SPA-04', 'Months with an SPA-01 rate more than twice the overall rate',
           count(*)
    FROM (SELECT date_trunc('month', admission_date) AS m,
                 avg((visit_specialty <> provider_specialty)::int) AS rate
          FROM visit_sources WHERE provider_known GROUP BY 1) x
    WHERE rate > 2 * (SELECT avg((visit_specialty <> provider_specialty)::int)
                      FROM visit_sources WHERE provider_known)

    UNION ALL
    -- What: counts visits (from 2025-07-01) whose own specialty differs from the department's name.
    -- Why:  same count as ENC-17; the second disagreement to explain.
    SELECT 'SPA-05', 'Visit specialty differs from the department name (from 2025-07-01)',
           count(*) FILTER (WHERE department_specialty IS NOT NULL AND visit_specialty <> department_specialty)
    FROM visit_sources

    UNION ALL
    -- What: of SPA-05, visits where the visit specialty equals the provider's CURRENT specialty but the
    --       department is another specialty.
    -- Why:  the overwritten history (PHX-13): a mover's visit in their old department labelled with
    --       their new specialty.
    SELECT 'SPA-06', 'SPA-05 where visit specialty = provider''s current specialty (overwritten history)',
           count(*) FILTER (WHERE department_specialty IS NOT NULL AND visit_specialty <> department_specialty
                              AND provider_known AND visit_specialty = provider_specialty)
    FROM visit_sources

    UNION ALL
    -- What: of SPA-05, visits where the department equals the provider's specialty but the visit
    --       specialty is something else.
    -- Why:  noise in the visit specialty itself: department and provider agree, the visit doesn't.
    SELECT 'SPA-07', 'SPA-05 where department = provider''s specialty but the visit specialty differs (noise)',
           count(*) FILTER (WHERE department_specialty IS NOT NULL AND visit_specialty <> department_specialty
                              AND provider_known AND department_specialty = provider_specialty)
    FROM visit_sources

    UNION ALL
    -- What: of SPA-05, visits where none of the three sources agree, or the provider is unknown.
    -- Why:  the remainder that neither explanation covers.
    SELECT 'SPA-08', 'SPA-05 where all three differ, or the provider is unknown',
           count(*) FILTER (WHERE department_specialty IS NOT NULL AND visit_specialty <> department_specialty
                              AND (NOT provider_known
                                   OR (visit_specialty <> provider_specialty
                                       AND department_specialty <> provider_specialty)))
    FROM visit_sources

    UNION ALL
    -- What: counts visits by unknown providers.
    -- Why:  for these the visit specialty is the only source.
    SELECT 'SPA-09', 'Visits by unknown providers (visit specialty is the only source)',
           count(*) FILTER (WHERE NOT provider_known)
    FROM visit_sources

    UNION ALL
    -- What: counts visits whose recommended specialty differs from the visit's own specialty.
    -- Why:  how many visits change specialty if the recommendation is adopted.
    SELECT 'SPA-10', 'Visits whose recommended specialty differs from the visit specialty',
           count(*) FILTER (WHERE recommended_specialty <> visit_specialty)
    FROM visit_recommended
) AS summary
ORDER BY check_id;

-- What: checks that SPA-06, SPA-07 and SPA-08 split SPA-05 exactly (every SPA-05 visit in exactly one of them).
-- Why:  the three explanations must account for every disagreement; "holds = f" would mean a visit is
--       explained twice or not at all.
WITH spa05 AS (
    -- What: the SPA-05 visits, with which of the three explanations each one matches.
    -- Why:  counting the matches per visit shows overlaps and gaps directly.
    SELECT (provider_known AND visit_specialty = provider_specialty)::int              AS spa06,
           (provider_known AND department_specialty = provider_specialty)::int        AS spa07,
           (NOT provider_known OR (visit_specialty <> provider_specialty
                                   AND department_specialty <> provider_specialty))::int AS spa08
    FROM visit_sources
    WHERE department_specialty IS NOT NULL AND visit_specialty <> department_specialty
)
SELECT count(*)                                AS spa05_visits,
       sum(spa06) + sum(spa07) + sum(spa08)    AS spa06_07_08_total,
       count(*) FILTER (WHERE spa06 + spa07 + spa08 <> 1) AS visits_not_in_exactly_one,
       count(*) = sum(spa06) + sum(spa07) + sum(spa08)
         AND count(*) FILTER (WHERE spa06 + spa07 + spa08 <> 1) = 0 AS holds
FROM spa05;

-- -------------------------------------------------------------------------------------
-- Detail
-- -------------------------------------------------------------------------------------

-- What: SPA-01 by month: visits compared, disagreements and rate.
-- Why:  shows whether the disagreement is steady over time (SPA-04).
SELECT to_char(date_trunc('month', admission_date), 'YYYY-MM') AS month,
       count(*)                                                AS visits,
       count(*) FILTER (WHERE visit_specialty <> provider_specialty) AS visit_vs_provider,
       round(100.0 * count(*) FILTER (WHERE visit_specialty <> provider_specialty) / count(*), 2) AS pct
FROM visit_sources
WHERE provider_known
GROUP BY 1
ORDER BY 1;

-- What: SPA-01 per provider: how many providers have 0, 1, 2... disagreements.
-- Why:  shows the disagreements are scattered thinly over almost every provider (SPA-02, SPA-03).
SELECT disagreements, count(*) AS providers
FROM (SELECT provider_id, count(*) FILTER (WHERE visit_specialty <> provider_specialty) AS disagreements
      FROM visit_sources WHERE provider_known GROUP BY provider_id) x
GROUP BY 1
ORDER BY 1;

-- What: both disagreements by hospital (from 2025-07-01, where the hospital is known).
-- Why:  tests whether the disagreements cluster in one hospital.
SELECT d.hospital_name,
       count(*)                                                                         AS visits,
       round(100.0 * count(*) FILTER (WHERE visit_specialty <> provider_specialty) / count(*), 2)   AS pct_visit_vs_provider,
       round(100.0 * count(*) FILTER (WHERE visit_specialty <> department_specialty) / count(*), 2) AS pct_visit_vs_department
FROM visit_sources vs
JOIN departments d ON d.department_id = vs.department_id
WHERE vs.provider_known
GROUP BY d.hospital_name
ORDER BY d.hospital_name;

-- What: SPA-05 split by movers vs other providers.
-- Why:  the visit-vs-department disagreement concentrates on movers (overwritten history).
SELECT CASE WHEN mm.provider_id IS NOT NULL THEN 'movers' ELSE 'other known providers' END AS providers,
       count(DISTINCT vs.provider_id)                                                           AS provider_count,
       count(*) FILTER (WHERE vs.department_specialty IS NOT NULL)                              AS visits_with_department,
       count(*) FILTER (WHERE vs.department_specialty IS NOT NULL
                          AND vs.visit_specialty <> vs.department_specialty)                    AS visit_vs_department,
       round(100.0 * count(*) FILTER (WHERE vs.department_specialty IS NOT NULL
                                        AND vs.visit_specialty <> vs.department_specialty)
             / nullif(count(*) FILTER (WHERE vs.department_specialty IS NOT NULL), 0), 1)       AS pct
FROM visit_sources vs
LEFT JOIN mover_moves mm ON mm.provider_id = vs.provider_id
WHERE vs.provider_known
GROUP BY 1
ORDER BY 1;

-- What: the impact table: visits per specialty under each choice of source (visit specialty,
--       provider's current specialty, recommended rule), and the difference.
-- Why:  shows how much Q1 (and through it Q3 and Q4) changes depending on the source chosen.
SELECT s.specialty_name,
       count(*) FILTER (WHERE vr.visit_specialty       = s.specialty_name) AS by_visit_specialty,
       count(*) FILTER (WHERE vr.provider_specialty    = s.specialty_name) AS by_provider_specialty,
       count(*) FILTER (WHERE vr.recommended_specialty = s.specialty_name) AS by_recommended_rule,
       count(*) FILTER (WHERE vr.recommended_specialty = s.specialty_name)
     - count(*) FILTER (WHERE vr.visit_specialty       = s.specialty_name) AS recommended_minus_visit
FROM specialties s
CROSS JOIN visit_recommended vr
GROUP BY s.specialty_id, s.specialty_name
ORDER BY s.specialty_id;
