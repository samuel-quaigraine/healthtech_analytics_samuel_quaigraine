-- =====================================================================================
-- File:    findings/procedures/procedures_checks.sql
-- Purpose: Data quality checks PRC-01 to PRC-12 on clinical.procedures.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/procedures/procedures_checks.sql
-- Output:  findings/output/procedures_checks.txt (feeds procedures_findings.md)
--          First result: summary with check_id | check_description | rows_found.
--          Then detail queries, each naming the check it explains.
-- Rules:   Sex mapped with ISO 5218 (1/M/m/Male = M; 2/F/f/Female = F; U and blank = Unknown).
--          "End of the data" = the last admission date in encounters (derived; 2026-08-31 in this extract).
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- What: runs every check and returns one summary row per check, sorted by check ID.
-- Why:  one table, one row per check, copied into procedures_findings.md.
WITH
-- What: the last admission date in the extract.
-- Why:  a procedure dated after it is in the extract's future (PRC-07).
data_end AS (
    SELECT max(admission_date) AS last_day FROM encounters
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts codes with more than one description, plus descriptions with more than one code.
    -- Why:  if 0, code and description agree one-to-one and either can label a procedure in Q2.
    SELECT 'PRC-01' AS check_id,
           'CPT code and description not one-to-one (codes or descriptions with 2+ partners)' AS check_description,
           (SELECT count(*) FROM (SELECT cpt_code FROM procedures GROUP BY cpt_code
                                  HAVING count(DISTINCT cpt_description) > 1) a)
         + (SELECT count(*) FROM (SELECT cpt_description FROM procedures GROUP BY cpt_description
                                  HAVING count(DISTINCT cpt_code) > 1) b) AS rows_found

    UNION ALL
    -- What: counts extra copies of rows identical apart from procedure_id.
    -- Why:  a copied procedure double-counts its pairs in Q2.
    SELECT 'PRC-02',
           'Exact duplicate rows (identical apart from procedure_id), extra rows',
           count(*) - count(DISTINCT (encounter_id, cpt_code, cpt_description, performed_at, provider_id))
    FROM procedures

    UNION ALL
    -- What: counts extra rows that repeat a code already on the same visit.
    -- Why:  a repeated procedure may be real (two blood draws) or a copy; either way it affects Q2 counts.
    SELECT 'PRC-03',
           'Same CPT code repeated on a visit, extra rows',
           count(*) - count(DISTINCT (encounter_id, cpt_code))
    FROM procedures

    UNION ALL
    -- What: counts procedures whose visit doesn't exist (anti-join: rows with no match in the other table).
    -- Why:  an orphan procedure can't be paired with diagnoses (Q2).
    SELECT 'PRC-04',
           'encounter_id not in encounters (orphan procedures)',
           count(*)
    FROM procedures p
    WHERE NOT EXISTS (SELECT 1 FROM encounters e WHERE e.encounter_id = p.encounter_id)

    UNION ALL
    -- What: counts procedures whose performing provider isn't in the providers table (anti-join).
    -- Why:  an unknown performer can't be attributed to a specialty.
    SELECT 'PRC-05',
           'provider_id not in providers',
           count(*)
    FROM procedures p
    WHERE NOT EXISTS (SELECT 1 FROM providers pr WHERE pr.provider_id = p.provider_id)

    UNION ALL
    -- What: counts procedures dated before their visit's admission or after its discharge.
    -- Why:  a procedure outside its visit may belong to another visit; matters for Q2 pairing.
    SELECT 'PRC-06',
           'Performed outside the visit''s admission-discharge dates',
           count(*)
    FROM procedures p
    JOIN encounters e ON e.encounter_id = p.encounter_id
    WHERE p.performed_at < e.admission_date OR p.performed_at > e.discharge_date

    UNION ALL
    -- What: counts procedures dated after the last day of the data.
    -- Why:  a procedure in the extract's future is either scheduled, not done, or wrongly dated.
    SELECT 'PRC-07',
           'Performed after the end of the data (' || min(d.last_day) || ')',
           count(*)
    FROM procedures p, data_end d
    WHERE p.performed_at > d.last_day

    UNION ALL
    -- What: counts procedures performed by someone other than the visit's provider.
    -- Why:  normal for some procedures, but a mismatch can also reveal a wrong provider on the visit.
    SELECT 'PRC-08',
           'Performing provider differs from the visit''s provider',
           count(*)
    FROM procedures p
    JOIN encounters e ON e.encounter_id = p.encounter_id
    WHERE p.provider_id <> e.provider_id

    UNION ALL
    -- What: counts visits with no procedure at all (anti-join from encounters).
    -- Why:  many consultations need none; context for Q2, which only sees visits with both sides.
    SELECT 'PRC-09',
           'Visits with no procedure',
           count(*)
    FROM encounters e
    WHERE NOT EXISTS (SELECT 1 FROM procedures p WHERE p.encounter_id = e.encounter_id)

    UNION ALL
    -- What: counts obstetric delivery procedures (59400) on patients coded male (ISO 5218).
    -- Why:  impossible if both fields were right; shows whether the code or the sex is unreliable.
    SELECT 'PRC-10',
           '59400 (obstetric delivery) on a patient coded male (ISO 5218)',
           count(*)
    FROM procedures p
    JOIN encounters e ON e.encounter_id = p.encounter_id
    JOIN patients pa  ON pa.patient_id  = e.patient_id
    WHERE p.cpt_code = '59400' AND pa.sex IN ('M', 'm', 'Male', '1')

    UNION ALL
    -- What: counts rows missing the code, description, date or provider.
    -- Why:  a procedure missing any of these can't be used in Q2 or the checks above.
    SELECT 'PRC-11',
           'Code, description, performed_at or provider_id missing or blank',
           count(*)
    FROM procedures
    WHERE coalesce(trim(cpt_code), '') = '' OR coalesce(trim(cpt_description), '') = ''
       OR performed_at IS NULL OR provider_id IS NULL

    UNION ALL
    -- What: counts codes that aren't exactly 5 digits.
    -- Why:  CPT codes are 5 characters; anything else is a typing error.
    SELECT 'PRC-12',
           'CPT code not exactly 5 digits',
           count(*)
    FROM procedures
    WHERE cpt_code !~ '^[0-9]{5}$'
) AS summary
ORDER BY check_id;

-- What: procedures dated outside their visit (PRC-06), split by whether the visit's dates are reversed.
-- Why:  shows whether the procedure date is wrong or the visit's own dates are (ENC-10).
SELECT CASE WHEN e.discharge_date < e.admission_date THEN 'visit discharged before admitted (ENC-10)'
            ELSE 'visit dates in normal order' END AS visit_dates,
       count(*) AS procedures_outside_visit
FROM procedures p
JOIN encounters e ON e.encounter_id = p.encounter_id
WHERE p.performed_at < e.admission_date OR p.performed_at > e.discharge_date
GROUP BY 1;

-- What: procedures after the end of the data (PRC-07): on open or closed visits, and how long after admission.
-- Why:  explains PRC-07: if all are on still-open visits, they are recent stays, not misdated old ones.
SELECT CASE WHEN e.discharge_date IS NULL THEN 'visit still open' ELSE 'visit closed' END AS visit_status,
       count(*)                                  AS procedures_after_end,
       min(p.performed_at)                       AS earliest,
       max(p.performed_at)                       AS latest,
       max(p.performed_at - e.admission_date)    AS max_days_after_admission
FROM procedures p
JOIN encounters e ON e.encounter_id = p.encounter_id
WHERE p.performed_at > (SELECT max(admission_date) FROM encounters)
GROUP BY 1;

-- What: provider mismatches (PRC-08), split by whether the visit's own provider is known.
-- Why:  if every mismatch is on a visit with an unknown provider (ENC-02), the procedure's provider
--       is a clue to who really saw the patient.
SELECT CASE WHEN EXISTS (SELECT 1 FROM providers pr WHERE pr.provider_id = e.provider_id)
            THEN 'visit provider known' ELSE 'visit provider unknown (ENC-02)' END AS visit_provider,
       count(*)                          AS procedures_with_other_provider,
       count(DISTINCT e.encounter_id)    AS visits
FROM procedures p
JOIN encounters e ON e.encounter_id = p.encounter_id
WHERE p.provider_id <> e.provider_id
GROUP BY 1;

-- What: of the visits with an unknown provider (ENC-02), how many have a procedure by a known provider.
-- Why:  sizes how many unknown-provider visits could be attributed through their procedures.
SELECT count(*)                                                     AS visits_with_unknown_provider,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM procedures p
                                      WHERE p.encounter_id = e.encounter_id)) AS with_a_procedure
FROM encounters e
WHERE NOT EXISTS (SELECT 1 FROM providers pr WHERE pr.provider_id = e.provider_id);

-- What: 59400 by the patient's mapped sex, with the share coded male.
-- Why:  context for PRC-10: if the male share matches men's share of all patients, the code ignores sex.
SELECT count(*)                                                   AS procedures_59400,
       count(*) FILTER (WHERE sex_clean = 'M')                    AS on_male,
       count(*) FILTER (WHERE sex_clean = 'F')                    AS on_female,
       count(*) FILTER (WHERE sex_clean = 'Unknown')              AS on_unknown,
       round(100.0 * count(*) FILTER (WHERE sex_clean = 'M') / count(*), 1) AS pct_male,
       count(*) FILTER (WHERE sex IN ('M', 'm', 'Male'))          AS on_male_without_iso_code_1
FROM (SELECT pa.sex,
             CASE WHEN pa.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                  WHEN pa.sex IN ('F', 'f', 'Female', '2') THEN 'F'
                  ELSE 'Unknown' END AS sex_clean
      FROM procedures p
      JOIN encounters e ON e.encounter_id = p.encounter_id
      JOIN patients pa  ON pa.patient_id  = e.patient_id
      WHERE p.cpt_code = '59400') x;
