-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_encounters.sql
-- Purpose: Field reliability of the encounters columns: visit type vs length of stay, admission
--          source and disposition; visit specialty vs provider and department; transfers
--          (FLD-16 to FLD-27).
-- Access:  Read-only against clinical. Creates only temporary views, which vanish when the
--          psql session ends; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_encounters.sql
-- Output:  findings/output/field_reliability_encounters.txt
--          Result 1: contradictions. Result 2: signal tests (from _signal_test.sql). Then crosstabs.
-- Rules:   Length-of-stay bands: 0 days, 1-2, 3-5, 6+ (closed visits with discharge >= admission).
--          0 days = same day (what outpatient means); 1-2, 3-5 and 6+ split the longer stays into short,
--          medium and long. Each band holds at least 16% of the emergency and inpatient stays (the
--          band-share query before the signal tests prints them), so no band is too small to test.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: each visit next to the same patient's previous visit's disposition and discharge date
--       (temporary view; "lag" = the value from the previous row, ordered by admission date then ID).
-- Why:  the transfer checks (FLD-26, FLD-27) compare a visit with the one before it.
CREATE TEMP VIEW visit_with_previous AS
SELECT e.encounter_id,
       e.admission_date,
       e.admission_source,
       lag(e.discharge_disposition) OVER w AS previous_disposition,
       lag(e.discharge_date)        OVER w AS previous_discharge
FROM encounters e
WINDOW w AS (PARTITION BY e.patient_id ORDER BY e.admission_date, e.encounter_id);

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions
-- -------------------------------------------------------------------------------------

-- What: runs every encounters contradiction check, one summary row each.
-- Why:  the counts behind the contradiction verdicts.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts outpatient visits that arrived by ambulance.
    -- Why:  an ambulance arrival usually means emergency or admission, not a same-day clinic visit.
    SELECT 'FLD-18' AS check_id,
           'encounters: outpatient visit arriving by ambulance (implausible)' AS check_description,
           count(*) AS rows_found
    FROM encounters
    WHERE visit_type = 'outpatient' AND admission_source = 'ambulance'

    UNION ALL
    -- What: counts outpatient visits that ended 'expired' (the patient died).
    -- Why:  a same-day clinic visit ending in death should be far rarer than an inpatient stay doing so.
    SELECT 'FLD-20',
           'encounters: outpatient visit ending ''expired'' (implausible)',
           count(*)
    FROM encounters
    WHERE visit_type = 'outpatient' AND discharge_disposition = 'expired'

    UNION ALL
    -- What: counts visits whose own specialty differs from their provider's specialty.
    -- Why:  the front-end copy should match the provider; same count as ENC-16.
    SELECT 'FLD-22',
           'encounters: visit specialty differs from provider specialty (contradiction)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.specialty_id <> p.specialty_id

    UNION ALL
    -- What: counts visits whose department name differs from the visit's own specialty name.
    -- Why:  departments mirror specialties; same count as ENC-17.
    SELECT 'FLD-24',
           'encounters: department name differs from visit specialty (contradiction)',
           count(*)
    FROM encounters e
    JOIN departments d ON d.department_id = e.department_id
    JOIN specialties s ON s.specialty_id  = e.specialty_id
    WHERE lower(trim(d.department_name)) <> lower(trim(s.specialty_name))

    UNION ALL
    -- What: counts visits starting within 1 day of the same patient's previous visit ending
    --       'transferred', whose admission source is NOT 'transfer'.
    -- Why:  a visit right after a transfer out should arrive as a transfer in.
    SELECT 'FLD-26',
           'encounters: visit within 1 day after a ''transferred'' discharge not marked as a transfer arrival',
           count(*)
    FROM visit_with_previous
    WHERE previous_disposition = 'transferred'
      AND admission_date - previous_discharge BETWEEN 0 AND 1
      AND admission_source <> 'transfer'
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Result 2: signal tests
-- -------------------------------------------------------------------------------------

-- What: every encounters pair under test, as (pair ID, group value, category value).
-- Why:  _signal_test.sql reads this view to compute chi-square, Cramer's V and the verdict.
CREATE TEMP VIEW tested_pairs AS
-- What: FLD-16: visit type against length-of-stay band.
-- Why:  visit type should decide how long a stay lasts (outpatient same-day, inpatient longer).
SELECT 'FLD-16' AS check_id,
       'encounters: visit type vs length of stay' AS pair,
       visit_type AS group_value,
       CASE WHEN discharge_date - admission_date = 0 THEN '0 days'
            WHEN discharge_date - admission_date <= 2 THEN '1-2 days'
            WHEN discharge_date - admission_date <= 5 THEN '3-5 days'
            ELSE '6+ days' END AS category_value
FROM encounters
WHERE discharge_date >= admission_date
UNION ALL
-- What: FLD-17: emergency vs inpatient only, against length-of-stay band.
-- Why:  emergency stays should be shorter than inpatient ones; tests whether the two labels differ.
SELECT 'FLD-17', 'encounters: emergency vs inpatient length of stay',
       visit_type,
       CASE WHEN discharge_date - admission_date = 0 THEN '0 days'
            WHEN discharge_date - admission_date <= 2 THEN '1-2 days'
            WHEN discharge_date - admission_date <= 5 THEN '3-5 days'
            ELSE '6+ days' END
FROM encounters
WHERE discharge_date >= admission_date AND visit_type IN ('emergency', 'inpatient')
UNION ALL
-- What: FLD-19: visit type against admission source.
-- Why:  emergencies should arrive by ambulance far more often than clinic visits.
SELECT 'FLD-19', 'encounters: visit type vs admission source', visit_type, admission_source
FROM encounters
UNION ALL
-- What: FLD-21: visit type against discharge disposition.
-- Why:  deaths, transfers and planned returns should cluster in inpatient and emergency visits.
SELECT 'FLD-21', 'encounters: visit type vs discharge disposition', visit_type, discharge_disposition
FROM encounters
UNION ALL
-- What: FLD-23: visit specialty against provider specialty, known providers.
-- Why:  the front-end copy should follow the provider almost exactly.
SELECT 'FLD-23', 'encounters: visit specialty vs provider specialty',
       e.specialty_id::text, p.specialty_id::text
FROM encounters e
JOIN providers p ON p.provider_id = e.provider_id
UNION ALL
-- What: FLD-25: visit specialty against the visit's department name, from 2025-07-01.
-- Why:  a visit should take place in its specialty's department.
SELECT 'FLD-25', 'encounters: visit specialty vs department name (from 2025-07-01)',
       s.specialty_name, d.department_name
FROM encounters e
JOIN departments d ON d.department_id = e.department_id
JOIN specialties s ON s.specialty_id  = e.specialty_id
UNION ALL
-- What: FLD-27: whether the previous visit ended 'transferred' against whether this visit arrived as
--       a 'transfer', for visits that have a previous visit.
-- Why:  if both fields were reliable, transfer arrivals would follow transfer discharges.
SELECT 'FLD-27', 'encounters: previous visit ended transferred vs arrival as transfer',
       CASE WHEN previous_disposition = 'transferred' THEN 'previous ended transferred'
            ELSE 'previous ended otherwise' END,
       CASE WHEN admission_source = 'transfer' THEN 'arrived as transfer' ELSE 'arrived otherwise' END
FROM visit_with_previous
WHERE previous_disposition IS NOT NULL;

-- What: the share of emergency and inpatient stays in each length-of-stay band (the FLD-17 pair).
-- Why:  backs the band choice in the header: no band may be too small to test.
SELECT category_value AS stay_band, count(*) AS stays,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_of_stays
FROM tested_pairs
WHERE check_id = 'FLD-17'
GROUP BY category_value
ORDER BY category_value;

-- What: computes the statistics and verdict for every pair in tested_pairs.
-- Why:  the shared method, kept in one file so every table uses exactly the same maths.
\ir _signal_test.sql

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-16/17 crosstab: share of each visit type's closed visits in each length-of-stay band.
-- Why:  shows outpatient visits are always same-day, while emergency and inpatient stays look identical.
SELECT visit_type,
       count(*)                                                                                         AS closed_visits,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date = 0) / count(*), 1)          AS pct_0_days,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date BETWEEN 1 AND 2) / count(*), 1) AS pct_1_2_days,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date BETWEEN 3 AND 5) / count(*), 1) AS pct_3_5_days,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date >= 6) / count(*), 1)          AS pct_6_plus_days,
       round(avg(discharge_date - admission_date), 2)                                                   AS avg_days
FROM encounters
WHERE discharge_date >= admission_date
GROUP BY visit_type
ORDER BY visit_type;

-- What: FLD-18/19 crosstab: share of each visit type arriving by each admission source.
-- Why:  shows whether emergencies arrive by ambulance more often than clinic visits do.
SELECT visit_type,
       count(*)                                                                            AS visits,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'ambulance') / count(*), 1) AS pct_ambulance,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'walk_in')   / count(*), 1) AS pct_walk_in,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'referral')  / count(*), 1) AS pct_referral,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'transfer')  / count(*), 1) AS pct_transfer,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'clinic')    / count(*), 1) AS pct_clinic
FROM encounters
GROUP BY visit_type
ORDER BY visit_type;

-- What: FLD-20/21 crosstab: share of each visit type ending in each disposition.
-- Why:  shows whether deaths, transfers and planned returns cluster where they should.
SELECT visit_type,
       count(*)                                                                                           AS visits,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'home')                / count(*), 1) AS pct_home,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'home_health')         / count(*), 1) AS pct_home_health,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'transferred')         / count(*), 1) AS pct_transferred,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'against_advice')      / count(*), 1) AS pct_against_advice,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'planned_readmission') / count(*), 1) AS pct_planned_readmission,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'expired')             / count(*), 1) AS pct_expired
FROM encounters
GROUP BY visit_type
ORDER BY visit_type;

-- What: FLD-22 to FLD-25 summary: how often the visit's specialty matches the provider's specialty
--       and the department's name.
-- Why:  a high match rate means the visit specialty is mostly reliable; the mismatches are exceptions.
SELECT 'visit specialty = provider specialty' AS comparison,
       count(*) AS visits_compared,
       count(*) FILTER (WHERE e.specialty_id = p.specialty_id) AS matching,
       round(100.0 * count(*) FILTER (WHERE e.specialty_id = p.specialty_id) / count(*), 1) AS pct_matching
FROM encounters e
JOIN providers p ON p.provider_id = e.provider_id
UNION ALL
SELECT 'visit specialty = department name (from 2025-07-01)',
       count(*),
       count(*) FILTER (WHERE lower(trim(d.department_name)) = lower(trim(s.specialty_name))),
       round(100.0 * count(*) FILTER (WHERE lower(trim(d.department_name)) = lower(trim(s.specialty_name)))
             / count(*), 1)
FROM encounters e
JOIN departments d ON d.department_id = e.department_id
JOIN specialties s ON s.specialty_id  = e.specialty_id;

-- What: FLD-26/27 crosstab: arrivals as 'transfer' after a previous visit that ended 'transferred'
--       or otherwise, overall and within 1 day.
-- Why:  shows whether transfer arrivals follow transfer discharges at all.
SELECT CASE WHEN previous_disposition = 'transferred' THEN 'previous ended transferred'
            ELSE 'previous ended otherwise' END                                          AS previous_visit,
       count(*)                                                                          AS visits,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'transfer') / count(*), 1) AS pct_arrived_as_transfer,
       count(*) FILTER (WHERE admission_date - previous_discharge BETWEEN 0 AND 1)       AS within_1_day,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'transfer'
                                        AND admission_date - previous_discharge BETWEEN 0 AND 1)
             / nullif(count(*) FILTER (WHERE admission_date - previous_discharge BETWEEN 0 AND 1), 0), 1)
                                                                                         AS pct_transfer_within_1_day
FROM visit_with_previous
WHERE previous_disposition IS NOT NULL
GROUP BY 1
ORDER BY 1;
