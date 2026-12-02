-- =====================================================================================
-- File:    findings/departments/departments_checks.sql
-- Purpose: Data quality checks DEP-01 to DEP-11 on clinical.departments.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/departments/departments_checks.sql
-- Output:  findings/output/departments_checks.txt (feeds departments_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table to compare with known_numbers.md and to copy into departments_findings.md.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts departments whose name is empty or only spaces.
    -- Why:  a nameless department could not be shown or matched to a specialty.
    SELECT 'DEP-01' AS check_id,
           'Department name missing or blank' AS check_description,
           count(*) AS rows_found
    FROM departments
    WHERE department_name IS NULL OR trim(department_name) = ''

    UNION ALL
    -- What: counts departments with no hospital ID or no hospital name.
    -- Why:  a department must belong to a hospital, or hospital-level reporting loses it.
    SELECT 'DEP-02',
           'Hospital ID or hospital name missing or blank',
           count(*)
    FROM departments
    WHERE hospital_id IS NULL OR hospital_name IS NULL OR trim(hospital_name) = ''

    UNION ALL
    -- What: counts hospital IDs that appear with two or more different hospital names.
    -- Why:  the hospital name is copied onto every row (not normalised); this tests the copies agree.
    SELECT 'DEP-03',
           'Hospital ID that appears with more than one hospital name',
           count(*)
    FROM (SELECT hospital_id FROM departments
          GROUP BY hospital_id HAVING count(DISTINCT hospital_name) > 1) AS x

    UNION ALL
    -- What: counts hospital names that appear with two or more different hospital IDs.
    -- Why:  the reverse of DEP-03; together they prove ID and name always match one to one.
    SELECT 'DEP-04',
           'Hospital name that appears with more than one hospital ID',
           count(*)
    FROM (SELECT hospital_name FROM departments
          GROUP BY hospital_name HAVING count(DISTINCT hospital_id) > 1) AS x

    UNION ALL
    -- What: counts extra rows that repeat a department name within the same hospital,
    --       ignoring capitals and spaces.
    -- Why:  two Cardiology rows in one hospital would split that department's activity.
    SELECT 'DEP-05',
           'Same department name twice in one hospital, extra rows',
           count(*) - count(DISTINCT (hospital_id, lower(trim(department_name))))
    FROM departments

    UNION ALL
    -- What: counts departments whose name matches no specialty
    --       (anti-join: rows with no match in the other table).
    -- Why:  department names are meant to mirror specialties; a stray name could not be mapped.
    SELECT 'DEP-06',
           'Department name that is not a specialty name',
           count(*)
    FROM departments d
    WHERE NOT EXISTS (SELECT 1 FROM specialties s
                      WHERE lower(trim(s.specialty_name)) = lower(trim(d.department_name)))

    UNION ALL
    -- What: pairs every hospital with every specialty (a cross join) and counts the pairs
    --       where the hospital has no department of that name.
    -- Why:  shows which services a hospital does not offer; reports must not mistake this for missing data.
    SELECT 'DEP-07',
           'Hospital without a department for a specialty (hospital x specialty pairs)',
           count(*)
    FROM (SELECT DISTINCT hospital_id FROM departments) h
    CROSS JOIN specialties s
    WHERE NOT EXISTS (SELECT 1 FROM departments d
                      WHERE d.hospital_id = h.hospital_id
                        AND lower(trim(d.department_name)) = lower(trim(s.specialty_name)))

    UNION ALL
    -- What: counts how many rows repeat a hospital name already stored on another row.
    -- Why:  measures the denormalisation (the same fact stored many times); harmless while DEP-03/04 are 0.
    SELECT 'DEP-08',
           'Hospital name repeated on every department row (not normalised), repeated rows',
           count(*) - count(DISTINCT hospital_id)
    FROM departments

    UNION ALL
    -- What: counts department or hospital names with extra spaces or written all in capitals or
    --       all in lower case.
    -- Why:  formatting slips are how hand-typed duplicates usually start.
    SELECT 'DEP-09',
           'Name with extra spaces, or written all upper / all lower case',
           count(*)
    FROM departments
    WHERE department_name <> trim(department_name) OR department_name ~ '\s{2,}'
       OR department_name = upper(department_name) OR department_name = lower(department_name)
       OR hospital_name <> trim(hospital_name) OR hospital_name ~ '\s{2,}'
       OR hospital_name = upper(hospital_name) OR hospital_name = lower(hospital_name)

    UNION ALL
    -- What: counts departments that no provider is currently assigned to (anti-join with providers).
    -- Why:  an empty department is worth knowing; providers.department_id holds only the current one.
    SELECT 'DEP-10',
           'Department with no provider currently assigned',
           count(*)
    FROM departments d
    WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.department_id = d.department_id)

    UNION ALL
    -- What: counts departments that never appear on an encounter (anti-join with encounters).
    -- Why:  encounters only record a department from 2025-07-01; a department with none would be suspicious.
    SELECT 'DEP-11',
           'Department never recorded on an encounter',
           count(*)
    FROM departments d
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.department_id = d.department_id)
) AS summary
ORDER BY check_id;

-- What: lists each hospital-and-specialty pair with no department.
-- Why:  names the gaps counted by DEP-07 (expected: Tema General without Oncology, Neurology, Psychiatry).
SELECT h.hospital_id, h.hospital_name, s.specialty_id, s.specialty_name
FROM (SELECT DISTINCT hospital_id, hospital_name FROM departments) h
CROSS JOIN specialties s
WHERE NOT EXISTS (SELECT 1 FROM departments d
                  WHERE d.hospital_id = h.hospital_id
                    AND lower(trim(d.department_name)) = lower(trim(s.specialty_name)))
ORDER BY h.hospital_id, s.specialty_id;

-- What: for each department, counts providers assigned today and encounters recorded there.
-- Why:  explains DEP-10 and DEP-11 row by row; the totals (318 providers, 81,254 encounters)
--       show no provider or dated encounter points to an unknown department.
SELECT d.department_id,
       d.department_name,
       d.hospital_name,
       (SELECT count(*) FROM providers p  WHERE p.department_id = d.department_id) AS providers_now,
       (SELECT count(*) FROM encounters e WHERE e.department_id = d.department_id) AS encounters
FROM departments d
ORDER BY d.department_id;
