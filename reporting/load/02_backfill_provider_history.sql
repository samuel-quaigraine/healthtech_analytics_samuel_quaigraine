-- =====================================================================================
-- File:    reporting/load/02_backfill_provider_history.sql
-- Purpose: Builds the Type 2 provider dimension on day one: every provider's periods, including the
--          29 movers' old departments, re-derived from the visits (never typed in by hand).
-- Access:  READS clinical (SELECT only); WRITES reporting.dim_provider. Temporary tables vanish at the
--          end of the session.
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- Design:  ADR 0004 section 3. Same move-date fitting as findings/provider_history/provider_history_checks.sql:
--          for each mover, the first-day-in-new-department that leaves the fewest visits that don't fit.
--          Expected at 1x: 29 movers, 289 others, 666 rows (checked by reporting/checks/verify_load.sql).
-- =====================================================================================

-- What: the day the system upgrade started recording a department on every visit (2025-07-01 in the
--       extract), stored in the psql variable :upgrade_date.
-- Why:  before it, history can only be inferred or assumed; from it, it is recorded (PHX-01, PHX-02).
SELECT min(admission_date) AS upgrade_date
FROM clinical.encounters
WHERE department_id IS NOT NULL
\gset

-- What: every visit with a recorded department by a known provider, next to the provider's current
--       department (temporary table).
-- Why:  the only evidence of where providers worked in the past (PHX-01).
CREATE TEMP TABLE dept_visits AS
SELECT e.provider_id, e.admission_date, e.department_id, p.department_id AS current_department_id
FROM clinical.encounters e
JOIN clinical.providers p ON p.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL;

-- What: the movers: providers with any visit in a department other than their current one, and that
--       other ("old") department.
-- Why:  the providers whose history has two departments (PHX-03; each mover has exactly one old one, PHX-07).
CREATE TEMP TABLE movers AS
SELECT provider_id,
       min(current_department_id)                                               AS new_department_id,
       min(department_id) FILTER (WHERE department_id <> current_department_id) AS old_department_id
FROM dept_visits
GROUP BY provider_id
HAVING count(*) FILTER (WHERE department_id <> current_department_id) > 0;

-- What: each mover's best move date: the day (one they saw a patient) that leaves the fewest visits on
--       the wrong side (before it but not in the old department, or from it but not in the new one).
-- Why:  one fitted date per mover explains 98.5% of their visits (PHX-05, PHX-06).
CREATE TEMP TABLE mover_moves AS
WITH
-- What: per mover and day, visits NOT in the old department and visits NOT in the new department.
-- Why:  the two kinds of misfit, depending on which side of the move date the day falls.
per_day AS (
    SELECT v.provider_id, v.admission_date,
           count(*) FILTER (WHERE v.department_id <> m.old_department_id) AS not_old,
           count(*) FILTER (WHERE v.department_id <> m.new_department_id) AS not_new
    FROM dept_visits v
    JOIN movers m ON m.provider_id = v.provider_id
    GROUP BY v.provider_id, v.admission_date
),
-- What: for each candidate day, misfits before it plus misfits from it onwards (running totals).
-- Why:  the total misfits if the provider moved on that day.
running AS (
    SELECT provider_id, admission_date,
           coalesce(sum(not_old) OVER (PARTITION BY provider_id ORDER BY admission_date
                                       ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)
         + sum(not_new) OVER (PARTITION BY provider_id ORDER BY admission_date
                              ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING) AS misfits
    FROM per_day
)
-- What: keeps, per mover, the day with the fewest misfits (the earliest on a tie).
-- Why:  that day becomes valid_from of the provider's current row.
SELECT DISTINCT ON (r.provider_id)
       r.provider_id, r.admission_date AS move_date, m.old_department_id
FROM running r
JOIN movers m ON m.provider_id = r.provider_id
ORDER BY r.provider_id, r.misfits, r.admission_date;

-- What: every provider with their current department, hospital and specialty (temporary table).
-- Why:  the source for every period's row below.
CREATE TEMP TABLE provider_now AS
SELECT p.provider_id, p.full_name, p.npi,
       p.department_id, d.department_name, d.hospital_name,
       p.specialty_id, s.specialty_name
FROM clinical.providers p
LEFT JOIN clinical.departments d ON d.department_id = p.department_id
LEFT JOIN clinical.specialties s ON s.specialty_id  = p.specialty_id;

-- What: the "Unknown provider" row, key -1, valid for all dates.
-- Why:  240 visits name providers missing from the extract (ENC-02, PHX-12); they point here (R-11).
INSERT INTO reporting.dim_provider (provider_key, provider_id, full_name, valid_from, valid_to, is_current,
                                    history_basis)
VALUES (-1, NULL, 'Unknown provider', DATE '1900-01-01', DATE '9999-12-31', true, 'unknown');

-- What: providers who never moved: one row up to the day before the upgrade (current department
--       ASSUMED) and one open row from the upgrade (RECORDED), same department in both.
-- Why:  the split lets every visit carry how much we really know: before July 2025 a move would be
--       invisible (low confidence, PHX-11); from July 2025 it would have been seen (high, PHX-04).
INSERT INTO reporting.dim_provider (provider_id, full_name, npi, department_id, department_name, hospital_name,
                                    specialty_id, specialty_name, valid_from, valid_to, is_current, history_basis)
SELECT n.provider_id, n.full_name, n.npi, n.department_id, n.department_name, n.hospital_name,
       n.specialty_id, n.specialty_name, x.valid_from, x.valid_to, x.is_current, x.history_basis
FROM provider_now n
CROSS JOIN (VALUES (DATE '1900-01-01', :'upgrade_date'::date - 1, false, 'assumed'),
                   (:'upgrade_date'::date, DATE '9999-12-31', true, 'recorded'))
           AS x (valid_from, valid_to, is_current, history_basis)
WHERE n.provider_id NOT IN (SELECT provider_id FROM movers);

-- What: the movers' two periods in their OLD department, with the old department's specialty: before
--       the upgrade (INFERRED, assuming one move) and from the upgrade to the day before the move (RECORDED).
-- Why:  their past visits must be reported where they worked then, not where they work now (PHX-13).
INSERT INTO reporting.dim_provider (provider_id, full_name, npi, department_id, department_name, hospital_name,
                                    specialty_id, specialty_name, valid_from, valid_to, is_current, history_basis)
SELECT n.provider_id, n.full_name, n.npi, od.department_id, od.department_name, od.hospital_name,
       os.specialty_id, os.specialty_name, x.valid_from, x.valid_to, false, x.history_basis
FROM mover_moves mm
JOIN provider_now n             ON n.provider_id    = mm.provider_id
JOIN clinical.departments od    ON od.department_id = mm.old_department_id
JOIN clinical.specialties os    ON os.specialty_name = od.department_name
CROSS JOIN LATERAL (VALUES (DATE '1900-01-01', :'upgrade_date'::date - 1, 'inferred'),
                           (:'upgrade_date'::date, mm.move_date - 1, 'recorded'))
           AS x (valid_from, valid_to, history_basis)
WHERE x.valid_from <= x.valid_to;

-- What: the movers' open row in their CURRENT department, from the fitted move date (RECORDED).
-- Why:  where they work now, and since when.
INSERT INTO reporting.dim_provider (provider_id, full_name, npi, department_id, department_name, hospital_name,
                                    specialty_id, specialty_name, valid_from, valid_to, is_current, history_basis)
SELECT n.provider_id, n.full_name, n.npi, n.department_id, n.department_name, n.hospital_name,
       n.specialty_id, n.specialty_name, mm.move_date, DATE '9999-12-31', true, 'recorded'
FROM mover_moves mm
JOIN provider_now n ON n.provider_id = mm.provider_id;
