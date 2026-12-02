-- =====================================================================================
-- File:    findings/specialties/specialties_checks.sql
-- Purpose: Data quality checks SPE-01 to SPE-06 on clinical.specialties.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/specialties/specialties_checks.sql
-- Output:  findings/output/specialties_checks.txt (feeds specialties_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table to compare with known_numbers.md and to copy into specialties_findings.md.
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts specialties whose name is empty or only spaces.
    -- Why:  a nameless specialty would show up as a blank row in every report by specialty (Q1, Q3, Q4).
    SELECT 'SPE-01' AS check_id,
           'Specialty name missing or blank' AS check_description,
           count(*) AS rows_found
    FROM specialties
    WHERE specialty_name IS NULL OR trim(specialty_name) = ''

    UNION ALL
    -- What: counts extra rows that repeat a name already used, ignoring capitals and spaces.
    -- Why:  two rows for one specialty would split its numbers in two in Q1, Q3 and Q4.
    SELECT 'SPE-02',
           'Specialty name used more than once (ignoring case and spaces), extra rows',
           count(*) - count(DISTINCT lower(trim(specialty_name)))
    FROM specialties

    UNION ALL
    -- What: counts names with leading/trailing or doubled spaces, or written all in capitals or all
    --       in lower case.
    -- Why:  formatting slips are how hand-typed duplicates usually start, and they look untidy in reports.
    SELECT 'SPE-03',
           'Specialty name with extra spaces, or written all upper / all lower case',
           count(*)
    FROM specialties
    WHERE specialty_name <> trim(specialty_name)
       OR specialty_name ~ '\s{2,}'
       OR specialty_name = upper(specialty_name)
       OR specialty_name = lower(specialty_name)

    UNION ALL
    -- What: counts specialties with no department of the same name in any hospital
    --       (an anti-join: rows with no match in the other table).
    -- Why:  department names are meant to mirror specialties; a specialty with no department
    --       could not be placed in any hospital.
    SELECT 'SPE-04',
           'Specialty with no department of the same name in any hospital',
           count(*)
    FROM specialties s
    WHERE NOT EXISTS (SELECT 1 FROM departments d
                      WHERE lower(trim(d.department_name)) = lower(trim(s.specialty_name)))

    UNION ALL
    -- What: counts specialties that no provider belongs to (anti-join with providers).
    -- Why:  an unused specialty is harmless but worth knowing; it would always report zero.
    SELECT 'SPE-05',
           'Specialty with no provider',
           count(*)
    FROM specialties s
    WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.specialty_id = s.specialty_id)

    UNION ALL
    -- What: counts specialties that never appear on an encounter (anti-join with encounters).
    -- Why:  Q1, Q3 and Q4 group encounters by specialty; a specialty with none would be an empty row.
    SELECT 'SPE-06',
           'Specialty never used on an encounter',
           count(*)
    FROM specialties s
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.specialty_id = s.specialty_id)
) AS summary
ORDER BY check_id;

-- What: for each specialty, counts departments with the same name, providers, and encounters.
-- Why:  explains SPE-04, SPE-05 and SPE-06 row by row, and the totals (318 providers, 138,688
--       encounters) prove every provider and encounter carries a valid specialty ID.
SELECT s.specialty_id,
       s.specialty_name,
       (SELECT count(*) FROM departments d
         WHERE lower(trim(d.department_name)) = lower(trim(s.specialty_name))) AS departments_same_name,
       (SELECT count(*) FROM providers p WHERE p.specialty_id = s.specialty_id)  AS providers,
       (SELECT count(*) FROM encounters e WHERE e.specialty_id = s.specialty_id) AS encounters
FROM specialties s
ORDER BY s.specialty_id;
