-- =====================================================================================
-- File:    findings/relationships/relationships_checks.sql
-- Purpose: Checks REL-01 to REL-16 on how the clinical tables link together: missing
--          constraints, orphan links, empty visits and the shapes visits come in.
-- Access:  Read-only. Only SELECTs (including one read of the system catalogue); nothing changes.
-- Run:     ./scripts/psql.sh findings/relationships/relationships_checks.sql
-- Output:  findings/output/relationships_checks.txt (feeds relationships_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- Rules:   "Empty visit" = a visit with no diagnosis, no procedure and no bill.
--          "Duplicate copy" = the higher-ID visit of a pair with the same patient, provider,
--          admission date and visit type (as in ENC-11).
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table to compare with known_numbers.md and to copy into relationships_findings.md.
WITH
-- What: the distinct visits that have a diagnosis, a procedure, a bill; each table read once.
-- Why:  joining to these lists is fast; a lookup per visit would rescan the child tables
--       (they have no index on encounter_id).
diagnosed AS (SELECT DISTINCT encounter_id FROM diagnoses),
treated   AS (SELECT DISTINCT encounter_id FROM procedures),
billed    AS (SELECT DISTINCT encounter_id FROM billing),
-- What: every visit with three yes/no flags (has a diagnosis, a procedure, a bill) and whether it
--       is a duplicate copy.
-- Why:  all the coverage checks below are counts over these flags.
visit_flags AS (
    SELECT e.encounter_id,
           e.admission_date,
           d.encounter_id IS NOT NULL AS has_diagnosis,
           t.encounter_id IS NOT NULL AS has_procedure,
           b.encounter_id IS NOT NULL AS has_bill,
           row_number() OVER (PARTITION BY e.patient_id, e.provider_id, e.admission_date, e.visit_type
                              ORDER BY e.encounter_id) > 1                         AS is_duplicate_copy
    FROM encounters e
    LEFT JOIN diagnosed d ON d.encounter_id = e.encounter_id
    LEFT JOIN treated   t ON t.encounter_id = e.encounter_id
    LEFT JOIN billed    b ON b.encounter_id = e.encounter_id
),
-- What: one row per link between tables with the number of child rows pointing at nothing
--       (anti-joins: rows with no match in the other table).
-- Why:  REL-02 adds these up; the detail query lists them one by one.
orphan_links AS (
    SELECT 'encounters.patient_id -> patients' AS link, count(*) AS orphan_rows
    FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM patients p WHERE p.patient_id = e.patient_id)
    UNION ALL
    SELECT 'encounters.provider_id -> providers', count(*)
    FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)
    UNION ALL
    SELECT 'encounters.department_id -> departments (when filled)', count(*)
    FROM encounters e WHERE e.department_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = e.department_id)
    UNION ALL
    SELECT 'encounters.specialty_id -> specialties', count(*)
    FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = e.specialty_id)
    UNION ALL
    SELECT 'providers.specialty_id -> specialties', count(*)
    FROM providers p WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = p.specialty_id)
    UNION ALL
    SELECT 'providers.department_id -> departments', count(*)
    FROM providers p WHERE NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = p.department_id)
    UNION ALL
    SELECT 'diagnoses.encounter_id -> encounters', count(*)
    FROM diagnoses d WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = d.encounter_id)
    UNION ALL
    SELECT 'procedures.encounter_id -> encounters', count(*)
    FROM procedures p WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = p.encounter_id)
    UNION ALL
    SELECT 'procedures.provider_id -> providers', count(*)
    FROM procedures p WHERE NOT EXISTS (SELECT 1 FROM providers pr WHERE pr.provider_id = p.provider_id)
    UNION ALL
    SELECT 'billing.encounter_id -> encounters', count(*)
    FROM billing b WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id)
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts foreign keys (database rules that force a link to point at an existing row)
    --       defined on the clinical schema, by reading the system catalogue.
    -- Why:  with none, nothing stops orphan rows; every link must be checked by hand (REL-02).
    SELECT 'REL-01' AS check_id,
           'Foreign key constraints defined in the clinical schema' AS check_description,
           (SELECT count(*) FROM pg_constraint c
            JOIN pg_namespace n ON n.oid = c.connamespace
            WHERE n.nspname = 'clinical' AND c.contype = 'f') AS rows_found

    UNION ALL
    -- What: adds up the child rows that point at nothing, across all 10 links.
    -- Why:  the total size of the broken links that foreign keys would have prevented.
    SELECT 'REL-02',
           'Orphan child rows across all 10 links (see detail)',
           (SELECT sum(orphan_rows) FROM orphan_links)

    UNION ALL
    -- What: counts visits with no diagnosis, no procedure and no bill.
    -- Why:  such a visit has no clinical or financial content; counting it inflates Q1 and Q3.
    SELECT 'REL-03',
           'Empty visits (no diagnosis, no procedure, no bill)',
           count(*) FILTER (WHERE NOT has_diagnosis AND NOT has_procedure AND NOT has_bill)
    FROM visit_flags

    UNION ALL
    -- What: counts empty visits outside the 1135001+ ID block.
    -- Why:  if 0, the empty visits are confined to one block of IDs, like the duplicates.
    SELECT 'REL-04',
           'Empty visits outside the 1135001+ ID block',
           count(*) FILTER (WHERE NOT has_diagnosis AND NOT has_procedure AND NOT has_bill
                              AND encounter_id < 1135001)
    FROM visit_flags

    UNION ALL
    -- What: counts empty visits that are duplicate copies (ENC-11).
    -- Why:  separates the copies (clearly not real visits) from the rest of the empty visits.
    SELECT 'REL-05',
           'Empty visits that are duplicate copies (ENC-11)',
           count(*) FILTER (WHERE NOT has_diagnosis AND NOT has_procedure AND NOT has_bill
                              AND is_duplicate_copy)
    FROM visit_flags

    UNION ALL
    -- What: counts empty visits that are not duplicate copies.
    -- Why:  these could be cancellations, no-shows or failed loads; their nature is unclear.
    SELECT 'REL-06',
           'Empty visits that are not duplicate copies',
           count(*) FILTER (WHERE NOT has_diagnosis AND NOT has_procedure AND NOT has_bill
                              AND NOT is_duplicate_copy)
    FROM visit_flags

    UNION ALL
    -- What: counts how many of the 24 admission months contain no empty visit.
    -- Why:  late-arriving data (diagnoses and bills not loaded yet) would cluster in the last months;
    --       0 here means every month has empty visits.
    SELECT 'REL-07',
           'Admission months (of 24) with no empty visit',
           24 - count(DISTINCT date_trunc('month', admission_date))
                FILTER (WHERE NOT has_diagnosis AND NOT has_procedure AND NOT has_bill)
    FROM visit_flags

    UNION ALL
    -- What: counts visits with a diagnosis but no bill, or a bill but no diagnosis.
    -- Why:  if 0, diagnosis and bill always come together, so a visit is either documented or empty.
    SELECT 'REL-08',
           'Visits with a diagnosis but no bill, or a bill but no diagnosis',
           count(*) FILTER (WHERE has_diagnosis <> has_bill)
    FROM visit_flags

    UNION ALL
    -- What: counts visits with a procedure but no diagnosis.
    -- Why:  a treatment with no condition recorded couldn't appear in Q2's pairs.
    SELECT 'REL-09',
           'Visits with a procedure but no diagnosis',
           count(*) FILTER (WHERE has_procedure AND NOT has_diagnosis)
    FROM visit_flags

    UNION ALL
    -- What: counts visits with a diagnosis and a bill but no procedure.
    -- Why:  consultations with no procedure; real, but outside Q2's base.
    SELECT 'REL-10',
           'Visits with a diagnosis and a bill but no procedure',
           count(*) FILTER (WHERE has_diagnosis AND has_bill AND NOT has_procedure)
    FROM visit_flags

    UNION ALL
    -- What: counts visits with a diagnosis, a procedure and a bill.
    -- Why:  Q2's base: only these visits can show a diagnosis-procedure pair.
    SELECT 'REL-11',
           'Visits with a diagnosis, a procedure and a bill (Q2 base)',
           count(*) FILTER (WHERE has_diagnosis AND has_procedure AND has_bill)
    FROM visit_flags

    UNION ALL
    -- What: counts non-empty visits in the 1135001+ ID block.
    -- Why:  shows the block is not all bad: it also holds ordinary, documented visits.
    SELECT 'REL-12',
           'Non-empty visits in the 1135001+ ID block',
           count(*) FILTER (WHERE encounter_id >= 1135001
                              AND (has_diagnosis OR has_procedure OR has_bill))
    FROM visit_flags

    UNION ALL
    -- What: counts duplicate copies (ENC-11) that are not empty.
    -- Why:  a copy with its own diagnoses and bill is more likely a second real visit than a copy.
    SELECT 'REL-13',
           'Duplicate copies (ENC-11) that are not empty',
           count(*) FILTER (WHERE is_duplicate_copy AND (has_diagnosis OR has_procedure OR has_bill))
    FROM visit_flags

    UNION ALL
    -- What: counts admission months whose empty-visit rate is more than twice the overall rate.
    -- Why:  late-arriving data (diagnoses and bills not loaded yet) would pile up in the latest months;
    --       0 means the empty visits don't cluster in time.
    SELECT 'REL-14',
           'Admission months with an empty-visit rate more than twice the overall rate',
           count(*)
    FROM (SELECT date_trunc('month', admission_date) AS m,
                 avg((NOT has_diagnosis AND NOT has_procedure AND NOT has_bill)::int) AS rate
          FROM visit_flags GROUP BY 1) x
    WHERE rate > 2 * (SELECT avg((NOT has_diagnosis AND NOT has_procedure AND NOT has_bill)::int)
                      FROM visit_flags)

    UNION ALL
    -- What: the most days between a visit's admission and any procedure dated on it.
    -- Why:  how long after admission a visit can still gain rows: sets how far back a refresh reloads.
    SELECT 'REL-15',
           'Most days from admission to a procedure on the same visit',
           (SELECT max(p.performed_at - e.admission_date)
            FROM procedures p JOIN encounters e ON e.encounter_id = p.encounter_id)

    UNION ALL
    -- What: counts diagnoses dated after their visit's admission day.
    -- Why:  if 0, diagnoses (and bills, dated at admission: BIL-11) arrive with the visit, not later.
    SELECT 'REL-16',
           'Diagnoses dated after their visit''s admission day',
           (SELECT count(*)
            FROM diagnoses d JOIN encounters e ON e.encounter_id = d.encounter_id
            WHERE d.diagnosed_at > e.admission_date)
) AS summary
ORDER BY check_id;

-- What: the orphan count for each of the 10 links.
-- Why:  explains REL-02 link by link.
SELECT link, orphan_rows
FROM (
    SELECT 'encounters.patient_id -> patients' AS link, count(*) AS orphan_rows
    FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM patients p WHERE p.patient_id = e.patient_id)
    UNION ALL
    SELECT 'encounters.provider_id -> providers', count(*)
    FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM providers p WHERE p.provider_id = e.provider_id)
    UNION ALL
    SELECT 'encounters.department_id -> departments (when filled)', count(*)
    FROM encounters e WHERE e.department_id IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = e.department_id)
    UNION ALL
    SELECT 'encounters.specialty_id -> specialties', count(*)
    FROM encounters e WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = e.specialty_id)
    UNION ALL
    SELECT 'providers.specialty_id -> specialties', count(*)
    FROM providers p WHERE NOT EXISTS (SELECT 1 FROM specialties s WHERE s.specialty_id = p.specialty_id)
    UNION ALL
    SELECT 'providers.department_id -> departments', count(*)
    FROM providers p WHERE NOT EXISTS (SELECT 1 FROM departments d WHERE d.department_id = p.department_id)
    UNION ALL
    SELECT 'diagnoses.encounter_id -> encounters', count(*)
    FROM diagnoses d WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = d.encounter_id)
    UNION ALL
    SELECT 'procedures.encounter_id -> encounters', count(*)
    FROM procedures p WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = p.encounter_id)
    UNION ALL
    SELECT 'procedures.provider_id -> providers', count(*)
    FROM procedures p WHERE NOT EXISTS (SELECT 1 FROM providers pr WHERE pr.provider_id = p.provider_id)
    UNION ALL
    SELECT 'billing.encounter_id -> encounters', count(*)
    FROM billing b WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = b.encounter_id)
) x;

-- What: the shapes visits come in: every combination of has-diagnosis / has-procedure / has-bill,
--       with how many are duplicate copies, how many sit in the 1135001+ block, and their ID range.
-- Why:  explains REL-03 to REL-13 in one table: only three shapes exist.
SELECT has_diagnosis, has_procedure, has_bill,
       count(*)                                         AS visits,
       count(*) FILTER (WHERE is_duplicate_copy)        AS duplicate_copies,
       count(*) FILTER (WHERE encounter_id >= 1135001)  AS in_1135001_block,
       min(encounter_id)                                AS lowest_id,
       max(encounter_id)                                AS highest_id
FROM (SELECT e.encounter_id,
             d.encounter_id IS NOT NULL AS has_diagnosis,
             t.encounter_id IS NOT NULL AS has_procedure,
             b.encounter_id IS NOT NULL AS has_bill,
             row_number() OVER (PARTITION BY e.patient_id, e.provider_id, e.admission_date, e.visit_type
                                ORDER BY e.encounter_id) > 1 AS is_duplicate_copy
      FROM encounters e
      LEFT JOIN (SELECT DISTINCT encounter_id FROM diagnoses)  d ON d.encounter_id = e.encounter_id
      LEFT JOIN (SELECT DISTINCT encounter_id FROM procedures) t ON t.encounter_id = e.encounter_id
      LEFT JOIN (SELECT DISTINCT encounter_id FROM billing)    b ON b.encounter_id = e.encounter_id) x
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;

-- What: the one duplicate pair whose copy is not empty (REL-13), both visits side by side.
-- Why:  shows whether the "copy" is a copy at all: different discharge dates or outcomes mean two visits.
SELECT e.encounter_id, e.patient_id, e.provider_id, e.visit_type, e.admission_date, e.discharge_date,
       e.discharge_disposition,
       (SELECT count(*) FROM diagnoses d WHERE d.encounter_id = e.encounter_id) AS diagnoses,
       (SELECT count(*) FROM billing   b WHERE b.encounter_id = e.encounter_id) AS bills
FROM encounters e
WHERE (e.patient_id, e.provider_id, e.admission_date, e.visit_type) IN (
    SELECT patient_id, provider_id, admission_date, visit_type
    FROM (SELECT x.*, row_number() OVER (PARTITION BY patient_id, provider_id, admission_date, visit_type
                                         ORDER BY encounter_id) AS copy_number
          FROM encounters x) y
    WHERE copy_number > 1
      AND (EXISTS (SELECT 1 FROM diagnoses d WHERE d.encounter_id = y.encounter_id)
           OR EXISTS (SELECT 1 FROM billing b WHERE b.encounter_id = y.encounter_id)))
ORDER BY e.encounter_id;

-- What: empty visits per admission month, as a share of that month's visits.
-- Why:  explains REL-07: an even spread rules out late-arriving data as the cause.
SELECT to_char(date_trunc('month', e.admission_date), 'YYYY-MM') AS month,
       count(*) AS visits,
       count(*) FILTER (WHERE d.encounter_id IS NULL AND t.encounter_id IS NULL
                          AND b.encounter_id IS NULL) AS empty_visits
FROM encounters e
LEFT JOIN (SELECT DISTINCT encounter_id FROM diagnoses)  d ON d.encounter_id = e.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id FROM procedures) t ON t.encounter_id = e.encounter_id
LEFT JOIN (SELECT DISTINCT encounter_id FROM billing)    b ON b.encounter_id = e.encounter_id
GROUP BY 1
ORDER BY 1;

-- What: how long after admission a visit's discharge and procedures can be dated: the 50th, 99th
--       percentile and maximum, in days.
-- Why:  the refresh must reload far enough back to pick up discharges and procedures that arrive after
--       the admission; diagnoses and bills are dated on the admission day.
SELECT 'discharge' AS row_type,
       percentile_cont(0.5)  WITHIN GROUP (ORDER BY discharge_date - admission_date) AS median_days,
       percentile_cont(0.99) WITHIN GROUP (ORDER BY discharge_date - admission_date) AS p99_days,
       max(discharge_date - admission_date)                                         AS max_days
FROM encounters
WHERE discharge_date >= admission_date
UNION ALL
SELECT 'procedure',
       percentile_cont(0.5)  WITHIN GROUP (ORDER BY p.performed_at - e.admission_date),
       percentile_cont(0.99) WITHIN GROUP (ORDER BY p.performed_at - e.admission_date),
       max(p.performed_at - e.admission_date)
FROM procedures p
JOIN encounters e ON e.encounter_id = p.encounter_id
WHERE p.performed_at >= e.admission_date;
