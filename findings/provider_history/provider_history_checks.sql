-- =====================================================================================
-- File:    findings/provider_history/provider_history_checks.sql
-- Purpose: Recoverability audit for provider department history (PHX-01 to PHX-13): how much of
--          where each provider worked in the past can be rebuilt from the extract, and how much is lost.
-- Access:  Read-only against clinical. Creates only temporary tables (session-only, outside the
--          clinical schema), which vanish when the psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/provider_history/provider_history_checks.sql
-- Output:  findings/output/provider_history_checks.txt (feeds provider_history_findings.md, README.md)
-- Rules:   The only source of past departments is encounters.department_id, recorded from 2025-07-01
--          (the system upgrade). providers.department_id holds the CURRENT department only.
--          "Mover" = a provider with any visit recorded in a department other than their current one.
--          Move date fit: for each mover, try every date on which they saw a patient as the first day in
--          the new department; pick the date with the fewest visits that don't fit (before it in the old
--          department, from it in the new one). Visits that don't fit the best date are "strays".
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: loads the named dates and ID-block boundaries (upgrade date, ID blocks, scale-up steps).
-- Why:  each value is defined and explained once, in findings/_data_bounds.sql.
\ir ../_data_bounds.sql

-- What: every visit with a recorded department by a known provider, with the provider's current
--       department (temporary table).
-- Why:  the evidence base for every move: where the visit happened vs where the provider is now.
CREATE TEMP TABLE dept_visits AS
SELECT e.encounter_id, e.provider_id, e.admission_date, e.department_id,
       p.department_id AS current_department_id
FROM encounters e
JOIN providers p ON p.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL;

-- What: the movers: providers with any visit in another department, with that other ("old")
--       department (each mover has exactly one; PHX-07 checks).
-- Why:  the 29 providers whose history can be rebuilt.
CREATE TEMP TABLE movers AS
SELECT provider_id,
       min(current_department_id)                                            AS new_department_id,
       min(department_id) FILTER (WHERE department_id <> current_department_id) AS old_department_id,
       count(DISTINCT department_id)                                         AS departments_seen,
       count(*)                                                              AS visits_in_window
FROM dept_visits
GROUP BY provider_id
HAVING count(*) FILTER (WHERE department_id <> current_department_id) > 0;

-- What: for each mover and each candidate move date (a day they saw a patient), the number of visits
--       that don't fit: before the date but not in the old department, plus on/after the date but not
--       in the new department. Running totals over the visits in date order do this in one pass.
-- Why:  the best move date is the candidate with the fewest misfits.
CREATE TEMP TABLE move_fit AS
WITH per_day AS (
    -- What: per mover and day: visits not in the old department, and visits not in the new one.
    -- Why:  the two kinds of misfit, depending on which side of the move date the day falls.
    SELECT v.provider_id, v.admission_date,
           count(*) FILTER (WHERE v.department_id <> m.old_department_id) AS not_old,
           count(*) FILTER (WHERE v.department_id <> m.new_department_id) AS not_new
    FROM dept_visits v
    JOIN movers m ON m.provider_id = v.provider_id
    GROUP BY v.provider_id, v.admission_date
),
running AS (
    -- What: for each candidate day, misfits before it (not in old) and misfits from it on (not in new).
    -- Why:  "sum over earlier days" and "sum over this and later days" via window running totals.
    SELECT provider_id, admission_date AS candidate_move_date,
           coalesce(sum(not_old) OVER (PARTITION BY provider_id ORDER BY admission_date
                                       ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS misfit_before,
           sum(not_new) OVER (PARTITION BY provider_id ORDER BY admission_date
                              ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING)              AS misfit_after
    FROM per_day
)
SELECT DISTINCT ON (provider_id)
       provider_id, candidate_move_date AS estimated_move_date,
       misfit_before + misfit_after     AS strays
FROM running
ORDER BY provider_id, misfit_before + misfit_after, candidate_move_date;

-- -------------------------------------------------------------------------------------
-- Result 1: summary
-- -------------------------------------------------------------------------------------

-- What: runs every recoverability check, one summary row each.
-- Why:  the counts behind the recoverable-vs-lost table in README.md.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts visits with a recorded department.
    -- Why:  the only evidence of past departments; everything recoverable comes from these.
    SELECT 'PHX-01' AS check_id,
           'Visits with a recorded department (from ' || :'upgrade_date' || ')' AS check_description,
           count(*) AS rows_found
    FROM encounters WHERE department_id IS NOT NULL

    UNION ALL
    -- What: counts visits with no department (all before 2025-07-01).
    -- Why:  for these, where the provider worked is not recorded anywhere in the extract.
    SELECT 'PHX-02', 'Visits with no recorded department (before ' || :'upgrade_date' || ')',
           count(*)
    FROM encounters WHERE department_id IS NULL

    UNION ALL
    -- What: counts providers with any visit in a department other than their current one.
    -- Why:  the movers: providers whose history differs from "always in the current department".
    SELECT 'PHX-03', 'Providers with a visit in a department other than their current one (movers)',
           count(*)
    FROM movers

    UNION ALL
    -- What: counts known providers whose recorded visits are all in their current department.
    -- Why:  no move seen since July 2025; their history from then on is "current department throughout".
    SELECT 'PHX-04', 'Providers with every recorded visit in their current department',
           count(DISTINCT provider_id) - (SELECT count(*) FROM movers)
    FROM dept_visits

    UNION ALL
    -- What: counts the movers' visits with a recorded department.
    -- Why:  the visits the move dates are fitted on.
    SELECT 'PHX-05', 'Movers'' visits with a recorded department',
           sum(visits_in_window)
    FROM movers

    UNION ALL
    -- What: counts movers' visits that don't fit their single best move date.
    -- Why:  measures how well "one move per provider" explains the evidence; few strays = high confidence.
    SELECT 'PHX-06', 'Movers'' visits that don''t fit the best single move date (strays)',
           sum(strays)
    FROM move_fit

    UNION ALL
    -- What: counts movers seen in more than two departments.
    -- Why:  more than two would mean several moves, which one move date can't describe.
    SELECT 'PHX-07', 'Movers seen in more than two departments',
           count(*) FILTER (WHERE departments_seen > 2)
    FROM movers

    UNION ALL
    -- What: counts movers whose old and new departments are different specialties.
    -- Why:  if every move keeps the specialty, specialty can't reveal a move (PHX-08).
    SELECT 'PHX-08', 'Movers whose old and new department are different specialties',
           count(*)
    FROM movers m
    JOIN departments o ON o.department_id = m.old_department_id
    JOIN departments n ON n.department_id = m.new_department_id
    WHERE lower(o.department_name) <> lower(n.department_name)

    UNION ALL
    -- What: counts known providers whose most common visit specialty before 2025-07-01 differs from
    --       their most common visit specialty after it.
    -- Why:  if specialty never shifts, it carries no signal for moves before July 2025.
    SELECT 'PHX-09', 'Providers whose main visit specialty changes between before and after ' || :'upgrade_date',
           count(*)
    FROM (SELECT e.provider_id,
                 mode() WITHIN GROUP (ORDER BY e.specialty_id) FILTER (WHERE e.admission_date <  :'upgrade_date'::date) AS before_spec,
                 mode() WITHIN GROUP (ORDER BY e.specialty_id) FILTER (WHERE e.admission_date >= :'upgrade_date'::date) AS after_spec
          FROM encounters e
          JOIN providers p ON p.provider_id = e.provider_id
          GROUP BY e.provider_id) x
    WHERE before_spec <> after_spec

    UNION ALL
    -- What: counts movers' visits before 2025-07-01.
    -- Why:  if a mover moved only once and after July 2025, these were in the old department: inferable.
    SELECT 'PHX-10', 'Movers'' visits before ' || :'upgrade_date' || ' (department inferable as the old one)',
           count(*)
    FROM encounters e
    JOIN movers m ON m.provider_id = e.provider_id
    WHERE e.department_id IS NULL

    UNION ALL
    -- What: counts non-movers' visits before 2025-07-01.
    -- Why:  assumed to be in the current department, but a move before July 2025 would be invisible.
    SELECT 'PHX-11', 'Non-movers'' visits before ' || :'upgrade_date' || ' (department assumed, not verifiable)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.department_id IS NULL
      AND NOT EXISTS (SELECT 1 FROM movers m WHERE m.provider_id = e.provider_id)

    UNION ALL
    -- What: counts visits by providers not in the providers table (no current department at all).
    -- Why:  no department history can be built for an unknown provider (ENC-02).
    SELECT 'PHX-12', 'Visits by unknown providers (no history possible)',
           count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)

    UNION ALL
    -- What: counts visits BEFORE the move of movers whose move changed specialty, that are labelled
    --       with the NEW (current) specialty.
    -- Why:  shows the visit specialty is the provider's current specialty written onto past visits:
    --       these visits are reported under a specialty the provider didn't practise at the time.
    SELECT 'PHX-13', 'Pre-move visits of specialty-changing movers labelled with the new specialty',
           count(*)
    FROM movers m
    JOIN move_fit f    ON f.provider_id   = m.provider_id
    JOIN departments o ON o.department_id = m.old_department_id
    JOIN departments n ON n.department_id = m.new_department_id
    JOIN encounters e  ON e.provider_id   = m.provider_id AND e.admission_date < f.estimated_move_date
    JOIN specialties s ON s.specialty_id  = e.specialty_id
    WHERE lower(o.department_name) <> lower(n.department_name)
      AND s.specialty_name = n.department_name
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Detail
-- -------------------------------------------------------------------------------------

-- What: department coverage by month: visits, visits with a department, and the share.
-- Why:  shows the exact start of the evidence (2025-07-01) and that coverage is complete after it.
SELECT to_char(date_trunc('month', admission_date), 'YYYY-MM') AS month,
       count(*)                                                AS visits,
       count(department_id)                                    AS with_department,
       round(100.0 * count(department_id) / count(*), 1)       AS pct_with_department
FROM encounters
GROUP BY 1
ORDER BY 1;

-- What: one row per mover: old department, new (current) department, estimated move date, the visits
--       recorded before and after it, and the strays.
-- Why:  the list the Type 2 backfill will use (one closed period, one open period per mover).
SELECT m.provider_id,
       o.department_name || ' (' || o.hospital_name || ')' AS old_department,
       n.department_name || ' (' || n.hospital_name || ')' AS new_department,
       f.estimated_move_date,
       (SELECT count(*) FROM dept_visits v
         WHERE v.provider_id = m.provider_id AND v.admission_date <  f.estimated_move_date) AS visits_before_move,
       (SELECT count(*) FROM dept_visits v
         WHERE v.provider_id = m.provider_id AND v.admission_date >= f.estimated_move_date) AS visits_from_move,
       f.strays
FROM movers m
JOIN move_fit f     ON f.provider_id     = m.provider_id
JOIN departments o  ON o.department_id   = m.old_department_id
JOIN departments n  ON n.department_id   = m.new_department_id
ORDER BY f.estimated_move_date, m.provider_id;

-- What: moves by month and whether they change hospital.
-- Why:  shows the pace of moves (used to estimate unseen moves before July 2025) and their nature.
SELECT to_char(date_trunc('month', f.estimated_move_date), 'YYYY-MM') AS move_month,
       count(*)                                                       AS moves,
       count(*) FILTER (WHERE o.hospital_id <> n.hospital_id)         AS to_another_hospital
FROM move_fit f
JOIN movers m      ON m.provider_id   = f.provider_id
JOIN departments o ON o.department_id = m.old_department_id
JOIN departments n ON n.department_id = m.new_department_id
GROUP BY 1
ORDER BY 1;

-- What: the share of visits in the provider's current department, for movers vs non-movers.
-- Why:  non-movers match 100%: the evidence is clean apart from real moves. The overall share is FLD-15
--       (findings/output/field_reliability_providers.txt).
SELECT CASE WHEN m.provider_id IS NULL THEN 'non-movers' ELSE 'movers' END AS providers,
       count(DISTINCT v.provider_id)                                       AS provider_count,
       count(*)                                                            AS visits_with_department,
       round(100.0 * count(*) FILTER (WHERE v.department_id = v.current_department_id) / count(*), 1)
                                                                           AS pct_in_current_department
FROM dept_visits v
LEFT JOIN movers m ON m.provider_id = v.provider_id
GROUP BY 1
ORDER BY 1;

-- What: an ESTIMATE of moves that happened before the upgrade and left no trace, assuming the same pace
--       as the moves observed from the upgrade to the end of the data.
-- Why:  sizes what is lost; labelled as an estimate because the pace before the upgrade is unknown.
WITH months AS (
    -- What: the number of calendar months with visits after and before the upgrade date.
    -- Why:  the months observed set the pace; the months unobserved are what the pace is applied to.
    SELECT count(DISTINCT date_trunc('month', admission_date))
               FILTER (WHERE admission_date >= :'upgrade_date'::date) AS months_observed,
           count(DISTINCT date_trunc('month', admission_date))
               FILTER (WHERE admission_date <  :'upgrade_date'::date) AS months_unobserved
    FROM encounters
)
SELECT count(*)                                                               AS moves_observed,
       mo.months_observed,
       round(count(*)::numeric / mo.months_observed, 2)                       AS moves_per_month,
       mo.months_unobserved,
       round(count(*)::numeric / mo.months_observed * mo.months_unobserved, 0) AS estimated_unseen_moves
FROM move_fit, months mo
GROUP BY mo.months_observed, mo.months_unobserved;

-- What: for movers whose move changed specialty, the visit specialty recorded before and after the
--       estimated move date, compared with the old and new department's specialty.
-- Why:  if the visit specialty stays on the NEW specialty even before the move, it was overwritten
--       with the provider's current specialty: pre-move visits are reported under the wrong specialty
--       in Q1, Q3 and Q4, and specialty can't recover department history.
SELECT m.provider_id,
       o.department_name                                                           AS old_department,
       n.department_name                                                           AS new_department,
       f.estimated_move_date,
       count(*) FILTER (WHERE e.admission_date <  f.estimated_move_date)           AS visits_before_move,
       round(100.0 * count(*) FILTER (WHERE e.admission_date < f.estimated_move_date
                                        AND s.specialty_name = n.department_name)
             / nullif(count(*) FILTER (WHERE e.admission_date < f.estimated_move_date), 0), 1)
                                                                                   AS pct_before_labelled_new_specialty,
       round(100.0 * count(*) FILTER (WHERE e.admission_date < f.estimated_move_date
                                        AND s.specialty_name = o.department_name)
             / nullif(count(*) FILTER (WHERE e.admission_date < f.estimated_move_date), 0), 1)
                                                                                   AS pct_before_labelled_old_specialty
FROM movers m
JOIN move_fit f    ON f.provider_id   = m.provider_id
JOIN departments o ON o.department_id = m.old_department_id
JOIN departments n ON n.department_id = m.new_department_id
JOIN encounters e  ON e.provider_id   = m.provider_id
JOIN specialties s ON s.specialty_id  = e.specialty_id
WHERE lower(o.department_name) <> lower(n.department_name)
GROUP BY m.provider_id, o.department_name, n.department_name, f.estimated_move_date
ORDER BY f.estimated_move_date;
