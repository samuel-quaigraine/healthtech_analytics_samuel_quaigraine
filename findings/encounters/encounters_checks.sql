-- =====================================================================================
-- File:    findings/encounters/encounters_checks.sql
-- Purpose: Data quality checks ENC-01 to ENC-21 on clinical.encounters.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/encounters/encounters_checks.sql
-- Output:  findings/output/encounters_checks.txt (feeds encounters_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- Rules:   "Last month" = admissions from 2026-08-01, the final month of the extract.
--          "Death" = the patient's earliest discharge with disposition 'expired'.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: loads the named dates and ID-block boundaries (upgrade date, ID blocks, scale-up steps).
-- Why:  each value is defined and explained once, in findings/_data_bounds.sql.
\ir ../_data_bounds.sql

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table, one row per check, copied into encounters_findings.md.
WITH
-- What: each patient's date of death: the earliest discharge date of a visit that ended 'expired'.
-- Why:  any visit admitted after that date is impossible (ENC-12).
death AS (
    SELECT patient_id, min(discharge_date) AS death_date
    FROM encounters
    WHERE discharge_disposition = 'expired'
    GROUP BY patient_id
),
-- What: each visit next to the discharge date of the same patient's previous visit
--       (ordered by admission date, then ID; "lag" = the value from the previous row).
-- Why:  a visit that starts before the previous one ended is an overlap (ENC-14).
previous_visit AS (
    SELECT e.encounter_id,
           e.admission_date,
           lag(e.discharge_date) OVER (PARTITION BY e.patient_id
                                       ORDER BY e.admission_date, e.encounter_id) AS previous_discharge
    FROM encounters e
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts visits whose patient_id is not in the patients table
    --       (anti-join: rows with no match in the other table).
    -- Why:  visits for unknown patients can't be linked to a person; they may be test records.
    SELECT 'ENC-01' AS check_id,
           'patient_id not in patients (encounter rows)' AS check_description,
           count(*) AS rows_found
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM patients p WHERE p.patient_id = e.patient_id)

    UNION ALL
    -- What: counts visits whose provider_id is not in the providers table (anti-join).
    -- Why:  visits with an unknown provider have no provider specialty or department.
    SELECT 'ENC-02',
           'provider_id not in providers (encounter rows)',
           count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)

    UNION ALL
    -- What: counts visits with no department.
    -- Why:  the column only exists from the 2025-07-01 upgrade; this is the size of the gap.
    SELECT 'ENC-03',
           'department_id blank (visits before the ' || :'upgrade_date' || ' upgrade)',
           count(*)
    FROM encounters
    WHERE department_id IS NULL

    UNION ALL
    -- What: counts visits from 2025-07-01 onwards with no department.
    -- Why:  after the upgrade every visit should have one; a blank here would be a real gap.
    SELECT 'ENC-04',
           'department_id blank on or after ' || :'upgrade_date',
           count(*)
    FROM encounters
    WHERE department_id IS NULL AND admission_date >= :'upgrade_date'::date

    UNION ALL
    -- What: counts visits whose department_id is filled but not in the departments table (anti-join).
    -- Why:  an unknown department would break the provider-history reconstruction.
    SELECT 'ENC-05',
           'department_id filled but not in departments',
           count(*)
    FROM encounters e
    WHERE e.department_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = e.department_id)

    UNION ALL
    -- What: counts visits whose specialty_id is blank or not in the specialties table (anti-join).
    -- Why:  Q1, Q3 and Q4 group by specialty; such visits would fall out of every answer.
    SELECT 'ENC-06',
           'specialty_id missing or not in specialties',
           count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = e.specialty_id)

    UNION ALL
    -- What: counts visits with no discharge date (never closed).
    -- Why:  an open visit can't start Q3's 30-day readmission clock.
    SELECT 'ENC-07',
           'discharge_date blank (visit never closed)',
           count(*)
    FROM encounters
    WHERE discharge_date IS NULL

    UNION ALL
    -- What: counts open visits admitted before the last month of the data.
    -- Why:  patients still admitted at the extract date explain recent open visits, not older ones.
    SELECT 'ENC-08',
           'discharge_date blank and admitted before ' || :'last_month_start',
           count(*)
    FROM encounters
    WHERE discharge_date IS NULL AND admission_date < :'last_month_start'::date

    UNION ALL
    -- What: counts open visits (no discharge date) that nevertheless have a discharge disposition.
    -- Why:  "how the visit ended" can't be known for a visit that hasn't ended; one of the two fields is wrong.
    SELECT 'ENC-09',
           'discharge_date blank but discharge_disposition filled',
           count(*)
    FROM encounters
    WHERE discharge_date IS NULL AND discharge_disposition IS NOT NULL

    UNION ALL
    -- What: counts visits discharged before they were admitted.
    -- Why:  a negative stay is impossible; it would distort length of stay and readmission gaps (Q3).
    SELECT 'ENC-10',
           'Discharged before admitted',
           count(*)
    FROM encounters
    WHERE discharge_date < admission_date

    UNION ALL
    -- What: counts extra copies of a visit: same patient, provider, admission date and visit type.
    -- Why:  a copy looks like a same-day return: a false 0-day readmission (Q3) and double counting (Q1).
    SELECT 'ENC-11',
           'Duplicate visit (same patient, provider, admission_date, visit_type), extra copies',
           count(*) - count(DISTINCT (patient_id, provider_id, admission_date, visit_type))
    FROM encounters

    UNION ALL
    -- What: counts visits admitted after the patient's recorded death.
    -- Why:  impossible; such visits would be counted as readmissions in Q3 and as workload in Q1.
    SELECT 'ENC-12',
           'Visit admitted after the patient''s recorded death',
           count(*)
    FROM encounters e
    JOIN death d ON d.patient_id = e.patient_id
    WHERE e.admission_date > d.death_date

    UNION ALL
    -- What: counts visits admitted before the patient was born.
    -- Why:  impossible: either the birth date or the visit date is wrong.
    SELECT 'ENC-13',
           'Visit admitted before the patient was born',
           count(*)
    FROM encounters e
    JOIN patients p ON p.patient_id = e.patient_id
    WHERE e.admission_date < p.date_of_birth

    UNION ALL
    -- What: counts visits that start before the same patient's previous visit ended.
    -- Why:  overlapping stays give 0-day or negative gaps in Q3; may also be transfers or errors.
    SELECT 'ENC-14',
           'Visit starts before the same patient''s previous visit ended',
           count(*)
    FROM previous_visit
    WHERE admission_date < previous_discharge

    UNION ALL
    -- What: counts outpatient visits discharged on a different day from the one they started (later or earlier).
    -- Why:  outpatient means same-day; a later discharge would be a mislabelled visit type (Q1), an earlier one a
    --       reversed stay (ENC-10).
    SELECT 'ENC-15',
           'Outpatient visit not discharged on the same day',
           count(*)
    FROM encounters
    WHERE visit_type = 'outpatient' AND discharge_date <> admission_date

    UNION ALL
    -- What: counts visits whose own specialty differs from their provider's specialty.
    -- Why:  Q1, Q3 and Q4 change depending on which of the two is used (specialty attribution topic).
    SELECT 'ENC-16',
           'Encounter specialty differs from the provider''s specialty',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.specialty_id <> p.specialty_id

    UNION ALL
    -- What: counts visits whose department name differs from the visit's own specialty name.
    -- Why:  departments mirror specialties; a mismatch means the visit sits in another specialty's department.
    SELECT 'ENC-17',
           'Department name differs from the encounter''s specialty name',
           count(*)
    FROM encounters e
    JOIN departments d ON d.department_id = e.department_id
    JOIN specialties s ON s.specialty_id = e.specialty_id
    WHERE lower(trim(d.department_name)) <> lower(trim(s.specialty_name))

    UNION ALL
    -- What: counts missing IDs in the encounter ID sequence (expected IDs minus actual rows).
    -- Why:  gaps could mean deleted visits; harmless if nothing else points to the missing IDs.
    SELECT 'ENC-18',
           'Gaps in the encounter_id sequence (missing IDs)',
           (max(encounter_id) - min(encounter_id) + 1) - count(*)
    FROM encounters

    UNION ALL
    -- What: counts visits with a blank or unexpected visit type, admission source or disposition.
    -- Why:  values outside the known lists would be dropped or mislabelled by every report.
    SELECT 'ENC-19',
           'visit_type, admission_source or discharge_disposition blank or not in the known list',
           count(*)
    FROM encounters
    WHERE visit_type IS NULL OR visit_type NOT IN ('outpatient', 'inpatient', 'emergency')
       OR admission_source IS NULL
       OR admission_source NOT IN ('walk_in', 'referral', 'ambulance', 'transfer', 'clinic')
       OR discharge_disposition IS NULL
       OR discharge_disposition NOT IN ('home', 'home_health', 'transferred', 'against_advice',
                                        'planned_readmission', 'expired')

    UNION ALL
    -- What: counts visits in the high ID block from 1135001 upwards.
    -- Why:  bad rows cluster here (all empty visits, see relationships); worth tracking as a block.
    SELECT 'ENC-20',
           'Visit in the ' || :encounter_block_start || '+ ID block',
           count(*)
    FROM encounters
    WHERE encounter_id >= :encounter_block_start

    UNION ALL
    -- What: counts patients with more than one visit that ended 'expired' (died).
    -- Why:  a person can die only once; repeated deaths show the 'expired' value itself can't be trusted,
    --       which matters for Q3's death exclusion and for ENC-12.
    SELECT 'ENC-21',
           'Patient with more than one visit ending ''expired'' (patients)',
           count(*)
    FROM (SELECT patient_id FROM encounters
          WHERE discharge_disposition = 'expired'
          GROUP BY patient_id HAVING count(*) > 1) AS x
) AS summary
ORDER BY check_id;

-- What: unknown patients and providers: rows, distinct IDs and their ID ranges.
-- Why:  explains ENC-01 and ENC-02: the unknown IDs sit in their own ranges (999xxx, 9001-9995),
--       which points to test or out-of-extract records rather than random typos.
SELECT 'ENC-01 unknown patient' AS check_id, count(*) AS encounter_rows, count(DISTINCT patient_id) AS distinct_ids,
       min(patient_id) AS lowest_id, max(patient_id) AS highest_id
FROM encounters e
WHERE NOT EXISTS (SELECT 1 FROM patients p WHERE p.patient_id = e.patient_id)
UNION ALL
SELECT 'ENC-02 unknown provider', count(*), count(DISTINCT provider_id), min(provider_id), max(provider_id)
FROM encounters e
WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id);

-- What: open visits by admission month.
-- Why:  explains ENC-07 and ENC-08: recent ones are patients still admitted; older ones were never closed.
SELECT to_char(date_trunc('month', admission_date), 'YYYY-MM') AS admission_month,
       count(*) AS open_visits
FROM encounters
WHERE discharge_date IS NULL
GROUP BY 1
ORDER BY 1;

-- What: the dispositions recorded on open visits.
-- Why:  explains ENC-09: shows what "ending" is claimed for visits that never ended.
SELECT discharge_disposition, count(*) AS open_visits
FROM encounters
WHERE discharge_date IS NULL
GROUP BY 1
ORDER BY 2 DESC;

-- What: negative stays by how many days early the discharge is.
-- Why:  explains ENC-10: small negatives look like swapped or mistyped dates.
SELECT discharge_date - admission_date AS stay_days, count(*) AS visits
FROM encounters
WHERE discharge_date < admission_date
GROUP BY 1
ORDER BY 1;

-- What: where the duplicate copies sit: how many are in the 1135001+ block.
-- Why:  explains ENC-11: the copy (higher ID) of each duplicate pair, by ID block.
SELECT CASE WHEN encounter_id >= :encounter_block_start THEN :'encounter_block_start' || ' and above'
            ELSE 'below ' || :'encounter_block_start' END AS id_block,
       count(*) AS duplicate_copies
FROM (SELECT encounter_id,
             row_number() OVER (PARTITION BY patient_id, provider_id, admission_date, visit_type
                                ORDER BY encounter_id) AS copy_number
      FROM encounters) x
WHERE copy_number > 1
GROUP BY 1
ORDER BY 1;

-- What: visits after death: how many patients are affected and how long after death the visits are.
-- Why:  explains ENC-12; a handful of patients with many visits would point to one wrong 'expired' flag.
WITH death AS (
    SELECT patient_id, min(discharge_date) AS death_date
    FROM encounters
    WHERE discharge_disposition = 'expired'
    GROUP BY patient_id
)
SELECT count(DISTINCT d.patient_id)                     AS patients_with_expired_visit,
       count(DISTINCT e.patient_id)                     AS patients_seen_after_death,
       count(e.encounter_id)                            AS visits_after_death,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY e.admission_date - d.death_date) AS median_days_after,
       max(e.admission_date - d.death_date)             AS max_days_after
FROM death d
LEFT JOIN encounters e ON e.patient_id = d.patient_id AND e.admission_date > d.death_date;

-- What: overlap counted two ways: against the previous visit only, and against any earlier visit.
-- Why:  ENC-14 uses the previous visit; the stricter count shows the range.
SELECT count(*) FILTER (WHERE admission_date < previous_discharge) AS overlaps_previous_visit,
       count(*) FILTER (WHERE admission_date < latest_earlier_discharge) AS overlaps_any_earlier_visit
FROM (SELECT admission_date,
             lag(discharge_date) OVER w AS previous_discharge,
             max(discharge_date) OVER (w ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS latest_earlier_discharge
      FROM encounters
      WINDOW w AS (PARTITION BY patient_id ORDER BY admission_date, encounter_id)) x;

-- What: specialty mismatches (ENC-16) and department mismatches (ENC-17) by visit type.
-- Why:  shows whether the disagreement is spread evenly or concentrated in one kind of visit.
SELECT e.visit_type,
       count(*) FILTER (WHERE e.specialty_id <> p.specialty_id) AS enc16_specialty_mismatch,
       count(*) FILTER (WHERE lower(trim(d.department_name)) <> lower(trim(s.specialty_name))) AS enc17_department_mismatch
FROM encounters e
LEFT JOIN providers   p ON p.provider_id   = e.provider_id
LEFT JOIN departments d ON d.department_id = e.department_id
LEFT JOIN specialties s ON s.specialty_id  = e.specialty_id
GROUP BY e.visit_type
ORDER BY e.visit_type;

-- What: the missing encounter IDs, grouped into runs. IDs are generated within each block of
--       10,000,000 (the copy number in scaled data, encounter_id / 10,000,000; the sample is one block).
-- Why:  explains ENC-18: shows where the gaps are. Generating per block keeps this fast on scaled data,
--       where the copies' ID offsets would otherwise mean walking tens of millions of unused numbers.
WITH id_blocks AS (
    SELECT encounter_id / 10000000 AS block, min(encounter_id) AS lo, max(encounter_id) AS hi
    FROM encounters GROUP BY 1
)
SELECT min(missing_id) AS gap_from, max(missing_id) AS gap_to, count(*) AS missing_ids
FROM (SELECT g AS missing_id, g - row_number() OVER (ORDER BY g) AS run
      FROM id_blocks b
      CROSS JOIN LATERAL generate_series(b.lo, b.hi) AS g
      WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = g)) x
GROUP BY run
ORDER BY gap_from;

-- What: counts diagnoses, procedures and bills that point to one of the missing encounter IDs
--       (missing IDs generated per block of 10,000,000, as above).
-- Why:  backs ENC-18's "nothing references them": if all three are 0, the gaps hide no lost visits.
WITH id_blocks AS (
    -- What: the lowest and highest encounter ID in each block (one block per scaled copy).
    -- Why:  gaps are looked for inside each copy's own range, not across the offsets between copies.
    SELECT encounter_id / :row_step AS block, min(encounter_id) AS lo, max(encounter_id) AS hi
    FROM encounters GROUP BY 1
),
missing AS (
    -- What: every ID between a block's lowest and highest that no visit uses.
    -- Why:  these are the gaps ENC-18 counts.
    SELECT g AS encounter_id
    FROM id_blocks b
    CROSS JOIN LATERAL generate_series(b.lo, b.hi) AS g
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = g)
)
SELECT (SELECT count(*) FROM missing)                                                   AS missing_ids,
       (SELECT count(*) FROM diagnoses  WHERE encounter_id IN (SELECT encounter_id FROM missing)) AS diagnoses_pointing_there,
       (SELECT count(*) FROM procedures WHERE encounter_id IN (SELECT encounter_id FROM missing)) AS procedures_pointing_there,
       (SELECT count(*) FROM billing    WHERE encounter_id IN (SELECT encounter_id FROM missing)) AS bills_pointing_there;
