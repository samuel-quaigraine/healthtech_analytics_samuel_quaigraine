-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_providers.sql
-- Purpose: Field reliability of the providers columns: specialty vs department, active flag vs
--          activity, hire date vs visits, title, current vs visit department (FLD-08 to FLD-15).
-- Access:  Read-only against clinical. Creates only temporary views, which vanish when the
--          psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_providers.sql
-- Output:  findings/output/field_reliability_providers.txt
--          Result 1: contradictions. Result 2: signal tests (from _signal_test.sql). Then crosstabs.
-- Rules:   "Last 30 days" = admissions from the last admission date minus 29 days (derived; from 2026-08-02 in
--          this extract).
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions
-- -------------------------------------------------------------------------------------

-- What: runs every providers contradiction check, one summary row each.
-- Why:  the counts behind the contradiction verdicts.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts providers whose specialty name differs from their current department's name.
    -- Why:  departments mirror specialties; same count as PRO-10.
    SELECT 'FLD-08' AS check_id,
           'providers: specialty differs from current department name (contradiction)' AS check_description,
           count(*) AS rows_found
    FROM providers p
    JOIN specialties s ON s.specialty_id  = p.specialty_id
    JOIN departments d ON d.department_id = p.department_id
    WHERE lower(trim(s.specialty_name)) <> lower(trim(d.department_name))

    UNION ALL
    -- What: counts providers marked inactive who have visits in the last 30 days of the data.
    -- Why:  "inactive" should mean not working; same count as PRO-07.
    SELECT 'FLD-10',
           'providers: inactive but with visits in the last 30 days of data (contradiction)',
           count(*)
    FROM providers p
    WHERE p.active = false
      AND EXISTS (SELECT 1 FROM encounters e
                  WHERE e.provider_id = p.provider_id
                    AND e.admission_date >= (SELECT max(admission_date) - 29 FROM encounters))

    UNION ALL
    -- What: counts visits admitted before their provider's hire date.
    -- Why:  nobody sees patients before being hired; same count as PRO-12.
    SELECT 'FLD-12',
           'providers: visit before the provider''s hire date (contradiction)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.admission_date < p.hired_at

    UNION ALL
    -- What: counts providers whose name does NOT start with "Dr." (nurses, physician assistants...).
    -- Why:  tests the assumption that non-doctor staff are included (the brief doesn't say).
    SELECT 'FLD-13',
           'providers: titled other than "Dr." (nurses, physician assistants)',
           count(*)
    FROM providers
    WHERE full_name NOT LIKE 'Dr. %'

    UNION ALL
    -- What: counts visits from 2025-07-01 recorded in a department other than the provider's current one.
    -- Why:  the evidence of department moves (or of wrong department entries).
    SELECT 'FLD-14',
           'providers: visit department differs from provider''s current department (from 2025-07-01)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL AND e.department_id <> p.department_id
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Result 2: signal tests
-- -------------------------------------------------------------------------------------

-- What: every providers pair under test, as (pair ID, group value, category value).
-- Why:  _signal_test.sql reads this view to compute chi-square, Cramer's V and the verdict.
CREATE TEMP VIEW tested_pairs AS
-- What: FLD-09: provider specialty against current department name.
-- Why:  should be a perfect match (V = 1): a positive control showing the test detects real links.
SELECT 'FLD-09' AS check_id,
       'providers: specialty vs current department name' AS pair,
       s.specialty_name AS group_value,
       d.department_name AS category_value
FROM providers p
JOIN specialties s ON s.specialty_id  = p.specialty_id
JOIN departments d ON d.department_id = p.department_id
UNION ALL
-- What: FLD-11: active flag against having visits in the last 30 days.
-- Why:  if "active" meant working, inactive providers would have no recent visits.
SELECT 'FLD-11', 'providers: active flag vs visits in the last 30 days',
       CASE WHEN p.active THEN 'active' ELSE 'inactive' END,
       CASE WHEN EXISTS (SELECT 1 FROM encounters e
                         WHERE e.provider_id = p.provider_id
                           AND e.admission_date >= (SELECT max(admission_date) - 29 FROM encounters))
            THEN 'recent visits' ELSE 'no recent visits' END
FROM providers p
UNION ALL
-- What: FLD-15: provider's current department against the department recorded on the visit,
--       for visits from 2025-07-01 by known providers.
-- Why:  if the visit's department is reliable it should mostly follow the provider's department.
SELECT 'FLD-15', 'providers/encounters: current department vs visit department (from 2025-07-01)',
       p.department_id::text, e.department_id::text
FROM encounters e
JOIN providers p ON p.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL;

-- What: computes the statistics and verdict for every pair in tested_pairs.
-- Why:  the shared method, kept in one file so every table uses exactly the same maths.
\ir _signal_test.sql

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-10/11 crosstab: providers by active flag and whether they had visits in the last 30 days.
-- Why:  shows "inactive" providers are as busy at the end of the data as active ones.
SELECT CASE WHEN p.active THEN 'active' ELSE 'inactive' END AS status,
       count(*)                                             AS providers,
       count(*) FILTER (WHERE recent.visits > 0)            AS with_recent_visits,
       round(avg(recent.visits), 1)                         AS avg_visits_last_30_days
FROM providers p
CROSS JOIN LATERAL (
    SELECT count(*) AS visits
    FROM encounters e
    WHERE e.provider_id = p.provider_id
      AND e.admission_date >= (SELECT max(admission_date) - 29 FROM encounters)
) recent
GROUP BY 1
ORDER BY 1;

-- What: FLD-14/15 summary: of the visits from 2025-07-01 by known providers, how many are in the
--       provider's current department, and how many providers ever appear in another department.
-- Why:  a high match rate means the visit's department is reliable; the mismatches are the move evidence.
SELECT count(*)                                                        AS visits_with_department,
       count(*) FILTER (WHERE e.department_id = p.department_id)       AS in_current_department,
       round(100.0 * count(*) FILTER (WHERE e.department_id = p.department_id) / count(*), 1)
                                                                       AS pct_in_current_department,
       count(DISTINCT p.provider_id) FILTER (WHERE e.department_id <> p.department_id)
                                                                       AS providers_seen_elsewhere,
       count(*) FILTER (WHERE e.department_id <> p.department_id
                          AND d_visit.hospital_id <> d_now.hospital_id) AS mismatches_in_other_hospital
FROM encounters e
JOIN providers p         ON p.provider_id         = e.provider_id
JOIN departments d_now   ON d_now.department_id   = p.department_id
JOIN departments d_visit ON d_visit.department_id = e.department_id
WHERE e.department_id IS NOT NULL;
