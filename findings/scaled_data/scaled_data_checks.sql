-- =====================================================================================
-- File:    findings/scaled_data/scaled_data_checks.sql
-- Purpose: Checks SCL-01 to SCL-09 that only make sense on scaled data: the ID-range checks re-expressed
--          within each copy, and proof that scale_up.py created no cross-copy artefacts.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     DB=healthtech_4x ./scripts/psql.sh findings/scaled_data/scaled_data_checks.sql
--          (on the 1x database every copy number is 0, so the counts equal the original checks)
-- Output:  findings/scaled_data/output/<scale>/scaled_data_checks.txt
-- Rules:   scale_up.py copy k adds k x 1,000,000 to patient IDs and k x 10,000,000 to encounter,
--          diagnosis, procedure and billing IDs. So "the position of an ID within its copy" is
--          patient_id % 1,000,000 and encounter_id % 10,000,000, and the copy number is the quotient.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: loads the named dates and ID-block boundaries (upgrade date, ID blocks, scale-up steps).
-- Why:  each value is defined and explained once, in findings/_data_bounds.sql.
\ir ../_data_bounds.sql

-- What: runs every scaled-data check and returns one summary row per check.
-- Why:  compared across 1x, 4x and 12x by scripts/compare_scaled.py.
WITH
-- What: the visits that have a diagnosis, a procedure or a bill (each child table read once).
-- Why:  needed for the empty-visit checks (SCL-03, SCL-04).
documented AS (
    SELECT encounter_id FROM diagnoses
    UNION SELECT encounter_id FROM procedures
    UNION SELECT encounter_id FROM billing
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts patients in the "second import" block, by their position within their copy.
    -- Why:  PAT-14 counts patient_id >= 740001, which every copied ID passes; this is the per-copy version.
    SELECT 'SCL-01' AS check_id,
           'Patients in the ' || :patient_block_start || '+ block within their copy (PAT-14, per copy)' AS check_description,
           count(*) FILTER (WHERE patient_id % :patient_step >= :patient_block_start) AS rows_found
    FROM patients

    UNION ALL
    -- What: counts visits in the 1135001+ block, by their position within their copy.
    -- Why:  the per-copy version of ENC-20.
    SELECT 'SCL-02', 'Visits in the ' || :encounter_block_start || '+ block within their copy (ENC-20, per copy)',
           count(*) FILTER (WHERE encounter_id % :row_step >= :encounter_block_start)
    FROM encounters

    UNION ALL
    -- What: counts empty visits outside the 1135001+ block of their copy.
    -- Why:  the per-copy version of REL-04; should stay 0.
    SELECT 'SCL-03', 'Empty visits outside the ' || :encounter_block_start || '+ block of their copy (REL-04, per copy)',
           count(*)
    FROM encounters e
    WHERE e.encounter_id % :row_step < :encounter_block_start
      AND NOT EXISTS (SELECT 1 FROM documented d WHERE d.encounter_id = e.encounter_id)

    UNION ALL
    -- What: counts documented (non-empty) visits inside the 1135001+ block of their copy.
    -- Why:  the per-copy version of REL-12.
    SELECT 'SCL-04', 'Non-empty visits in the ' || :encounter_block_start || '+ block of their copy (REL-12, per copy)',
           count(*)
    FROM encounters e
    WHERE e.encounter_id % :row_step >= :encounter_block_start
      AND EXISTS (SELECT 1 FROM documented d WHERE d.encounter_id = e.encounter_id)

    UNION ALL
    -- What: counts missing encounter IDs within each copy (expected IDs minus rows, per copy, summed).
    -- Why:  ENC-18 measures gaps across the whole ID range, which the copy offsets make huge; this is
    --       the per-copy version.
    SELECT 'SCL-05', 'Gaps in the encounter_id sequence within each copy (ENC-18, per copy)',
           sum(gaps)
    FROM (SELECT encounter_id / :row_step AS copy_no,
                 (max(encounter_id) - min(encounter_id) + 1) - count(*) AS gaps
          FROM encounters GROUP BY 1) x

    UNION ALL
    -- What: counts pairs of patients from DIFFERENT copies that share cleaned name and date of birth.
    -- Why:  scale_up.py must not create false duplicates across copies; should be 0.
    SELECT 'SCL-06', 'Patients matching a patient of another copy on name + date of birth (should be 0)',
           count(*)
    FROM patients a
    JOIN patients b
      ON lower(trim(a.first_name)) = lower(trim(b.first_name))
     AND lower(trim(a.last_name))  = lower(trim(b.last_name))
     AND a.date_of_birth = b.date_of_birth
     AND a.patient_id / :patient_step < b.patient_id / :patient_step

    UNION ALL
    -- What: counts orphan patient IDs on visits (no such patient) whose ID falls in a copy's valid range.
    -- Why:  the 999xxx orphans must stay outside every copy's 700001-740520 range; should be 0.
    SELECT 'SCL-07', 'Orphan patient IDs that fall inside a copy''s valid patient range (should be 0)',
           count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM patients p WHERE p.patient_id = e.patient_id)
      AND e.patient_id % :patient_step BETWEEN :patient_first AND :patient_last

    UNION ALL
    -- What: counts orphan bills whose encounter ID falls inside a copy's valid encounter range.
    -- Why:  the 2000451-2099463 orphans must stay outside every copy's 1000001-1138727 range; should be 0.
    SELECT 'SCL-08', 'Orphan bills whose encounter ID falls inside a copy''s valid range (should be 0)',
           count(*)
    FROM billing b
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id)
      AND b.encounter_id % :row_step BETWEEN :encounter_first AND :encounter_last

    UNION ALL
    -- What: counts visits whose patient belongs to a different copy than the visit itself.
    -- Why:  copies must stay self-contained (no visit added to another copy's patient); should be 0.
    SELECT 'SCL-09', 'Visits whose patient is in a different copy (should be 0)',
           count(*)
    FROM encounters e
    JOIN patients p ON p.patient_id = e.patient_id
    WHERE e.encounter_id / :row_step <> p.patient_id / :patient_step
) AS summary
ORDER BY check_id;

-- What: row counts of the eight tables in this database.
-- Why:  the denominators for the per-1,000-rows rates in the scaled comparison.
SELECT 'specialties' AS table_name, count(*) AS row_count FROM specialties
UNION ALL SELECT 'departments', count(*) FROM departments
UNION ALL SELECT 'providers',   count(*) FROM providers
UNION ALL SELECT 'patients',    count(*) FROM patients
UNION ALL SELECT 'encounters',  count(*) FROM encounters
UNION ALL SELECT 'diagnoses',   count(*) FROM diagnoses
UNION ALL SELECT 'procedures',  count(*) FROM procedures
UNION ALL SELECT 'billing',     count(*) FROM billing;
