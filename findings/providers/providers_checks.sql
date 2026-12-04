-- =====================================================================================
-- File:    findings/providers/providers_checks.sql
-- Purpose: Data quality checks PRO-01 to PRO-15 on clinical.providers.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/providers/providers_checks.sql
-- Output:  findings/output/providers_checks.txt (feeds providers_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table, one row per check, copied into providers_findings.md.
WITH
-- What: each provider with how many providers share their name, and how many share their name,
--       specialty AND department (window counts: counted per group, kept on every row).
-- Why:  separates likely duplicate records (PRO-01) from different people who share a name (PRO-02).
name_groups AS (
    SELECT p.*,
           count(*) OVER (PARTITION BY full_name)                              AS same_name,
           count(*) OVER (PARTITION BY full_name, specialty_id, department_id) AS same_name_spec_dept
    FROM providers p
),
-- What: splits each NPI, prefixed with '80840', into its 15 digits, numbered from the right.
-- Why:  the official NPI check digit uses the Luhn formula on '80840' + the NPI; this prepares PRO-03.
npi_digits AS (
    SELECT p.provider_id,
           pos,
           substr('80840' || p.npi, 16 - pos, 1)::int AS digit
    FROM providers p
    CROSS JOIN generate_series(1, 15) AS pos
),
-- What: applies the Luhn formula: double every second digit from the right (subtract 9 if over 9),
--       add everything up; a valid number's total ends in 0.
-- Why:  a real, issued NPI always passes; failing it means the NPI was made up.
npi_luhn AS (
    SELECT provider_id,
           sum(CASE WHEN pos % 2 = 0
                    THEN CASE WHEN digit * 2 > 9 THEN digit * 2 - 9 ELSE digit * 2 END
                    ELSE digit END) % 10 = 0 AS luhn_ok
    FROM npi_digits
    GROUP BY provider_id
),
-- What: the last admission date in the extract, and the start of its final 30 days.
-- Why:  "recent activity" for PRO-07 is measured against the end of the data, not today's date.
data_end AS (
    SELECT max(admission_date) AS last_day,
           max(admission_date) - 29 AS window_start
    FROM encounters
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts providers who share name, specialty and department with another provider.
    -- Why:  likely the same person entered twice; their encounters would be split across two IDs.
    SELECT 'PRO-01' AS check_id,
           'Same name, specialty and department as another provider (rows)' AS check_description,
           count(*) AS rows_found
    FROM name_groups
    WHERE same_name_spec_dept > 1

    UNION ALL
    -- What: counts providers who share a name with someone, but whose specialty and department
    --       combination is not repeated under that name.
    -- Why:  most likely different people with a common name; they must NOT be merged.
    SELECT 'PRO-02',
           'Name shared, but specialty or department differs (rows)',
           count(*)
    FROM name_groups
    WHERE same_name > 1 AND same_name_spec_dept = 1

    UNION ALL
    -- What: counts NPIs that fail the official Luhn check digit.
    -- Why:  if most fail, the NPI is synthetic and can't be used to identify or de-duplicate providers.
    SELECT 'PRO-03',
           'NPI fails the Luhn check digit (''80840'' + NPI)',
           count(*)
    FROM npi_luhn
    WHERE NOT luhn_ok

    UNION ALL
    -- What: counts extra rows that reuse an NPI already given to another provider.
    -- Why:  an NPI belongs to one person; a reused one would mean a duplicate or a typing error.
    SELECT 'PRO-04',
           'NPI used by more than one provider, extra rows',
           count(npi) - count(DISTINCT npi)
    FROM providers

    UNION ALL
    -- What: counts NPIs that are missing or not exactly 10 digits.
    -- Why:  the format rule for NPIs; a wrong length is a typing error.
    SELECT 'PRO-05',
           'NPI missing or not exactly 10 digits',
           count(*)
    FROM providers
    WHERE npi IS NULL OR npi !~ '^[0-9]{10}$'

    UNION ALL
    -- What: counts providers marked inactive.
    -- Why:  context for PRO-07; inactive providers would drop out of any report filtered on "active".
    SELECT 'PRO-06',
           'Provider marked inactive (active = false)',
           count(*)
    FROM providers
    WHERE active = false

    UNION ALL
    -- What: counts inactive providers who still have encounters in the last 30 days of the data.
    -- Why:  if they do, "active" is today's status, not a leaving date; filtering on it would drop real visits.
    SELECT 'PRO-07',
           'Inactive provider with encounters in the last 30 days of data',
           count(*)
    FROM providers p, data_end d
    WHERE p.active = false
      AND EXISTS (SELECT 1 FROM encounters e
                  WHERE e.provider_id = p.provider_id AND e.admission_date >= d.window_start)

    UNION ALL
    -- What: counts providers whose specialty_id is blank or not in the specialties table
    --       (anti-join: rows with no match in the other table).
    -- Why:  a provider with no valid specialty would fall out of every report by specialty.
    SELECT 'PRO-08',
           'specialty_id missing or not in specialties',
           count(*)
    FROM providers p
    WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = p.specialty_id)

    UNION ALL
    -- What: counts providers whose department_id is blank or not in the departments table (anti-join).
    -- Why:  a provider with no valid current department could not be placed in a hospital.
    SELECT 'PRO-09',
           'department_id missing or not in departments',
           count(*)
    FROM providers p
    WHERE NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = p.department_id)

    UNION ALL
    -- What: counts providers whose specialty name differs from their current department's name.
    -- Why:  departments mirror specialties; a mismatch would mean one of the two is wrong.
    SELECT 'PRO-10',
           'Provider specialty differs from current department name',
           count(*)
    FROM providers p
    JOIN specialties s ON s.specialty_id = p.specialty_id
    JOIN departments d ON d.department_id = p.department_id
    WHERE lower(trim(s.specialty_name)) <> lower(trim(d.department_name))

    UNION ALL
    -- What: counts providers whose name starts with the title "Dr.".
    -- Why:  hospitals usually record nurses and physician assistants as providers too; if all are "Dr.", the
    --       extract holds doctors only.
    SELECT 'PRO-11',
           'Provider titled "Dr." (all doctors: no nurses or physician assistants)',
           count(*)
    FROM providers
    WHERE full_name LIKE 'Dr. %'

    UNION ALL
    -- What: counts encounters admitted before their provider's hire date.
    -- Why:  impossible: it would mean a wrong hire date or a wrong provider on the encounter.
    SELECT 'PRO-12',
           'Encounter admitted before the provider was hired (encounter rows)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.admission_date < p.hired_at

    UNION ALL
    -- What: counts providers with no hire date, or hired after the last day of the data.
    -- Why:  a missing or future hire date can't be right for someone already seeing patients.
    SELECT 'PRO-13',
           'hired_at missing or after the end of the data',
           count(*)
    FROM providers p, data_end d
    WHERE p.hired_at IS NULL OR p.hired_at > d.last_day

    UNION ALL
    -- What: counts providers who never appear on an encounter (anti-join with encounters).
    -- Why:  a provider with no visits is harmless but may be a stray or test record.
    SELECT 'PRO-14',
           'Provider with no encounters',
           count(*)
    FROM providers p
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.provider_id = p.provider_id)

    UNION ALL
    -- What: counts names with extra spaces, or written all in capitals or all in lower case.
    -- Why:  formatting slips make the same person look like two (compare the patients table).
    SELECT 'PRO-15',
           'Name with extra spaces, or written all upper / all lower case',
           count(*)
    FROM providers
    WHERE full_name <> trim(full_name) OR full_name ~ '\s{2,}'
       OR full_name = upper(full_name) OR full_name = lower(full_name)
) AS summary
ORDER BY check_id;

-- What: lists providers sharing name, specialty and department with another provider. Each pair is
--       labelled by its lowest provider ID (name_group); names stay out of the output.
-- Why:  shows the rows behind PRO-01 so they can be reviewed in the database.
SELECT min(provider_id) OVER (PARTITION BY full_name, specialty_id, department_id) AS name_group,
       provider_id, specialty_id, department_id, hired_at
FROM (SELECT p.*, count(*) OVER (PARTITION BY full_name, specialty_id, department_id) AS n
      FROM providers p) x
WHERE n > 1
ORDER BY name_group, provider_id;

-- What: for each pair in PRO-01, compares their encounter counts and date ranges.
-- Why:  if both IDs see patients over the same period, they may be two real people rather than one
--       person entered twice; this decides the verdict.
SELECT p.name_group,
       p.provider_id,
       count(e.encounter_id) AS encounters,
       min(e.admission_date) AS first_visit,
       max(e.admission_date) AS last_visit
FROM (SELECT p.*,
             count(*) OVER (PARTITION BY full_name, specialty_id, department_id)            AS n,
             min(provider_id) OVER (PARTITION BY full_name, specialty_id, department_id)   AS name_group
      FROM providers p) p
LEFT JOIN encounters e ON e.provider_id = p.provider_id
WHERE p.n > 1
GROUP BY p.name_group, p.provider_id
ORDER BY p.name_group, p.provider_id;

-- What: lists the inactive providers with their last encounter date and their visits in the last 30 days.
-- Why:  explains PRO-06 and PRO-07: shows whether "inactive" providers are in fact still working.
SELECT p.provider_id,
       max(e.admission_date) AS last_visit,
       count(*) FILTER (WHERE e.admission_date >= (SELECT max(admission_date) - 29 FROM encounters))
           AS visits_last_30_days
FROM providers p
LEFT JOIN encounters e ON e.provider_id = p.provider_id
WHERE p.active = false
GROUP BY p.provider_id
ORDER BY p.provider_id;

-- What: gap between each provider's hire date and their first encounter, summarised.
-- Why:  supports PRO-12 and PRO-13: everyone was hired well before the data starts.
SELECT min(first_visit - hired_at) AS shortest_gap_days,
       max(first_visit - hired_at) AS longest_gap_days
FROM (SELECT p.provider_id, p.hired_at, min(e.admission_date) AS first_visit
      FROM providers p JOIN encounters e ON e.provider_id = p.provider_id
      GROUP BY p.provider_id, p.hired_at) x;
