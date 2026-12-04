-- =====================================================================================
-- File:    reporting/checks/00_setup.sql
-- Purpose: Shared set-up for the verification: the results table, the scale of this database, and the
--          visits left out of the fact (with the same flags the fact carries).
-- Access:  Read-only; creates temporary tables only.
-- Run:     through reporting/checks/verify_all.sql (the area files need these tables).
-- =====================================================================================

-- What: one row per check: id, what it tests, expected value, actual value, breakdown, source, and its
--       kind: 'self' (expected computed from clinical itself, or 0), 'fixed' (providers and codes, never
--       copied by scale_up.py) or 'scaled' (a 1x finding, multiplied by the scale).
-- Why:  every area file writes here; 99_report.sql judges all rows the same way.
CREATE TEMP TABLE verify_results (
    check_id           text    PRIMARY KEY,
    check_description  text    NOT NULL,
    expected_value     numeric NOT NULL,   -- the 1x finding, or a value computed from clinical
    actual             numeric,
    detail             text    NOT NULL DEFAULT '',
    source             text    NOT NULL,
    kind               text    NOT NULL CHECK (kind IN ('self', 'fixed', 'scaled'))
);

-- What: the scale of this database: clinical visits / 138,688 (1, 4 or 12), and whether it is whole.
-- Why:  1x findings are multiplied by it; an unknown scale can't be judged.
CREATE TEMP TABLE verify_scale AS
SELECT count(*) / 138688     AS factor,
       count(*) % 138688 = 0 AS is_whole
FROM clinical.encounters;

-- What: the clinical visits left out of the fact (empty duplicate copies, R-08), with the same flags the
--       fact carries, computed the same way.
-- Why:  visit-level findings counted every clinical visit, so they reconcile as fact + excluded = finding.
CREATE TEMP TABLE excluded_copies AS
WITH
-- What: each patient's recorded death date (first discharge of an 'expired' visit).
-- Why:  same definition as ENC-12 and the fact load.
death AS (
    SELECT patient_id, min(discharge_date) AS death_date
    FROM clinical.encounters WHERE discharge_disposition = 'expired'
    GROUP BY patient_id
),
-- What: every clinical visit with "starts before the patient's previous visit ended" (lag = previous row).
-- Why:  same definition as ENC-14 and the fact load.
overlap AS (
    SELECT encounter_id,
           coalesce(admission_date < lag(discharge_date) OVER (PARTITION BY patient_id
                                                               ORDER BY admission_date, encounter_id), false)
               AS overlaps_previous
    FROM clinical.encounters
)
SELECT e.encounter_id,
       coalesce(e.admission_date > d.death_date, false)                   AS after_recorded_death,
       o.overlaps_previous,
       CASE WHEN dd.specialty_key IS NOT NULL THEN dd.specialty_key
            WHEN dp.provider_key IS NOT NULL  THEN ps.specialty_key
            ELSE vs.specialty_key END <> vs.specialty_key                 AS specialty_differs,
       coalesce(dp.history_basis, 'unknown')                              AS history_basis
FROM clinical.encounters e
JOIN (SELECT DISTINCT source_id FROM reporting.quality_log WHERE rule_id = 'R-08') q ON q.source_id = e.encounter_id
JOIN overlap o                        ON o.encounter_id   = e.encounter_id
LEFT JOIN death d                     ON d.patient_id     = e.patient_id
LEFT JOIN reporting.dim_provider dp   ON dp.provider_id   = e.provider_id
                                     AND e.admission_date BETWEEN dp.valid_from AND dp.valid_to
LEFT JOIN reporting.dim_specialty ps  ON ps.specialty_id  = dp.specialty_id
LEFT JOIN reporting.dim_department dd ON dd.department_id = e.department_id
JOIN reporting.dim_specialty vs       ON vs.specialty_id  = e.specialty_id;
