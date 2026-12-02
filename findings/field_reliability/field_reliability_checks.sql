-- =====================================================================================
-- File:    findings/field_reliability/field_reliability_checks.sql
-- Purpose: Field reliability checks FLD-xx: can each column be trusted? Tests pairs of fields that
--          should agree (contradiction) or should be related (signal), table by table.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/field_reliability/field_reliability_checks.sql
-- Output:  findings/output/field_reliability_checks.txt (feeds field_reliability_findings.md)
--          Result 1: contradiction counts, check_id | check_description | rows_found.
--          Result 2: signal tests, one row per pair: rows tested, Cramer's V, largest deviation, verdict.
--          Then one crosstab per signal test.
-- Rules:   Sex mapped with ISO 5218 (1/M/m/Male = M; 2/F/f/Female = F; U and blank = Unknown).
--          Name-implied sex from a fixed reference list of first names (male / female / ambiguous);
--          names are used ONLY as evidence about the sex column, never to correct it.
--          Age in years = (admission date - date of birth) / 365.25.
--          Signal test: crosstab of field A (groups) against field B (categories). For each cell,
--          the group's share of category B is compared with B's overall share. Cramer's V (0 = no
--          link, 1 = one field fully decides the other) comes from the chi-square statistic:
--          V = sqrt(chi-square / (rows * (min(groups, categories) - 1))).
--          "No signal" = V below 0.05 AND every group within 3 percentage points of the overall share.
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below use short table names.
SET search_path TO clinical, public;

-- -------------------------------------------------------------------------------------
-- Result 1: contradictions (two fields that should agree and don't)
-- -------------------------------------------------------------------------------------

-- What: runs every contradiction check and returns one summary row per check, sorted by check ID.
-- Why:  the counts behind the "contradiction (bug)" verdicts in field_reliability_findings.md.
WITH
-- What: the city-to-region map: each of the 7 cities sits in exactly one region.
-- Why:  the reference for FLD-03.
city_region (city, region) AS (
    VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
           ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'), ('Ho', 'Volta')
)
SELECT check_id, check_description, rows_found
FROM (
    -- What: counts patients whose region is not the region their city is in.
    -- Why:  patients: city and region should agree; same count as PAT-10.
    SELECT 'FLD-03' AS check_id,
           'patients: city not in its stated region (contradiction)' AS check_description,
           count(*) AS rows_found
    FROM patients p
    JOIN city_region cr ON cr.city = p.city
    WHERE p.region <> cr.region

    UNION ALL
    -- What: counts patients born after the date they were registered.
    -- Why:  patients: birth must come before registration; same count as PAT-09.
    SELECT 'FLD-05',
           'patients: date of birth after registration date (contradiction)',
           count(*)
    FROM patients
    WHERE date_of_birth > registered_at

    UNION ALL
    -- What: counts Paediatrics visits (by the visit's specialty) by patients aged 18 or over.
    -- Why:  patients/encounters: Paediatrics treats children; adults there mean a wrong age or specialty.
    SELECT 'FLD-06',
           'patients: Paediatrics visit by a patient aged 18 or over (contradiction)',
           count(*)
    FROM encounters e
    JOIN patients p    ON p.patient_id   = e.patient_id
    JOIN specialties s ON s.specialty_id = e.specialty_id
    WHERE s.specialty_name = 'Paediatrics'
      AND (e.admission_date - p.date_of_birth) / 365.25 >= 18

    UNION ALL
    -- What: counts providers whose specialty name differs from their current department's name.
    -- Why:  providers: departments mirror specialties; same count as PRO-10.
    SELECT 'FLD-08',
           'providers: specialty differs from current department name (contradiction)',
           count(*)
    FROM providers p
    JOIN specialties s ON s.specialty_id  = p.specialty_id
    JOIN departments d ON d.department_id = p.department_id
    WHERE lower(trim(s.specialty_name)) <> lower(trim(d.department_name))

    UNION ALL
    -- What: counts providers marked inactive who have visits in the last 30 days of the data.
    -- Why:  providers: "inactive" should mean not working; same count as PRO-07.
    SELECT 'FLD-10',
           'providers: inactive but with visits in the last 30 days of data (contradiction)',
           count(*)
    FROM providers p
    WHERE p.active = false
      AND EXISTS (SELECT 1 FROM encounters e
                  WHERE e.provider_id = p.provider_id
                    AND e.admission_date >= (SELECT max(admission_date) - 29 FROM encounters))

    UNION ALL
    -- What: counts visits admitted before their provider's hire date.
    -- Why:  providers: nobody sees patients before being hired; same count as PRO-12.
    SELECT 'FLD-12',
           'providers: visit before the provider''s hire date (contradiction)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.admission_date < p.hired_at

    UNION ALL
    -- What: counts providers whose name does NOT start with "Dr." (nurses, physician assistants...).
    -- Why:  providers: tests the expectation (from my_summary.md) that non-doctor staff are included.
    SELECT 'FLD-13',
           'providers: titled other than "Dr." (nurses, physician assistants)',
           count(*)
    FROM providers
    WHERE full_name NOT LIKE 'Dr. %'

    UNION ALL
    -- What: counts visits from 2025-07-01 recorded in a department other than the provider's current one.
    -- Why:  providers/encounters: the evidence of department moves (or of wrong department entries).
    SELECT 'FLD-14',
           'providers: visit department differs from provider''s current department (from 2025-07-01)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL AND e.department_id <> p.department_id

    UNION ALL
    -- What: counts outpatient visits that arrived by ambulance.
    -- Why:  encounters: an ambulance arrival usually means emergency or admission, not a same-day clinic visit.
    SELECT 'FLD-18',
           'encounters: outpatient visit arriving by ambulance (implausible)',
           count(*)
    FROM encounters
    WHERE visit_type = 'outpatient' AND admission_source = 'ambulance'

    UNION ALL
    -- What: counts outpatient visits that ended 'expired' (the patient died).
    -- Why:  encounters: a same-day clinic visit ending in death should be very rare, far rarer than inpatient.
    SELECT 'FLD-20',
           'encounters: outpatient visit ending ''expired'' (implausible)',
           count(*)
    FROM encounters
    WHERE visit_type = 'outpatient' AND discharge_disposition = 'expired'

    UNION ALL
    -- What: counts visits whose own specialty differs from their provider's specialty.
    -- Why:  encounters: the front-end copy should match the provider; same count as ENC-16.
    SELECT 'FLD-22',
           'encounters: visit specialty differs from provider specialty (contradiction)',
           count(*)
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.specialty_id <> p.specialty_id

    UNION ALL
    -- What: counts visits whose department name differs from the visit's own specialty name.
    -- Why:  encounters: departments mirror specialties; same count as ENC-17.
    SELECT 'FLD-24',
           'encounters: department name differs from visit specialty (contradiction)',
           count(*)
    FROM encounters e
    JOIN departments d ON d.department_id = e.department_id
    JOIN specialties s ON s.specialty_id  = e.specialty_id
    WHERE lower(trim(d.department_name)) <> lower(trim(s.specialty_name))

    UNION ALL
    -- What: counts visits starting within 1 day of the same patient's previous visit ending 'transferred',
    --       whose admission source is NOT 'transfer'.
    -- Why:  encounters: a visit right after a transfer out should arrive as a transfer in.
    SELECT 'FLD-26',
           'encounters: visit within 1 day after a ''transferred'' discharge not marked as a transfer arrival',
           count(*)
    FROM (SELECT e.admission_date, e.admission_source,
                 lag(e.discharge_disposition) OVER w AS previous_disposition,
                 lag(e.discharge_date)        OVER w AS previous_discharge
          FROM encounters e
          WINDOW w AS (PARTITION BY e.patient_id ORDER BY e.admission_date, e.encounter_id)) x
    WHERE previous_disposition = 'transferred'
      AND admission_date - previous_discharge BETWEEN 0 AND 1
      AND admission_source <> 'transfer'

    UNION ALL
    -- What: counts clean codes (dot restored) that carry more than one description.
    -- Why:  diagnoses: code and description should be one-to-one; same count as DIA-03.
    SELECT 'FLD-28',
           'diagnoses: clean code with more than one description (contradiction)',
           count(*)
    FROM (SELECT CASE WHEN icd10_code !~ '\.' AND length(icd10_code) > 3
                      THEN left(icd10_code, 3) || '.' || substr(icd10_code, 4)
                      ELSE icd10_code END AS clean_code
          FROM diagnoses
          GROUP BY 1 HAVING count(DISTINCT icd10_description) > 1) x

    UNION ALL
    -- What: counts O80 (delivery) diagnoses on patients coded male (ISO 5218).
    -- Why:  diagnoses: a delivery on a man is impossible; same count as DIA-12.
    SELECT 'FLD-30',
           'diagnoses: O80 (delivery) on a patient coded male (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code = 'O80' AND p.sex IN ('M', 'm', 'Male', '1')

    UNION ALL
    -- What: counts C50.911 (right female breast cancer) diagnoses on patients coded male.
    -- Why:  diagnoses: the code itself says female; same count as DIA-13.
    SELECT 'FLD-31',
           'diagnoses: C50.911 (female breast cancer) on a patient coded male (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code IN ('C50.911', 'C50911') AND p.sex IN ('M', 'm', 'Male', '1')

    UNION ALL
    -- What: counts O80 (delivery) diagnoses on patients under 10 or over 60 at admission.
    -- Why:  diagnoses: childbirth at those ages is implausible; same count as DIA-14.
    SELECT 'FLD-33',
           'diagnoses: O80 (delivery) on a patient under 10 or over 60 (implausible)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code = 'O80'
      AND ((e.admission_date - p.date_of_birth) / 365.25 < 10
           OR (e.admission_date - p.date_of_birth) / 365.25 > 60)

    UNION ALL
    -- What: counts Z38.00 (newborn) diagnoses on patients over 1 year old at admission.
    -- Why:  diagnoses: a newborn code only fits a baby; same count as DIA-15.
    SELECT 'FLD-34',
           'diagnoses: Z38.00 (newborn) on a patient over 1 year old (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    WHERE d.icd10_code IN ('Z38.00', 'Z3800')
      AND (e.admission_date - p.date_of_birth) / 365.25 > 1

    UNION ALL
    -- What: counts visits with diagnoses whose number of primary diagnoses is not exactly one.
    -- Why:  diagnoses: "the" main condition must be one; same count as DIA-06 (no visit has zero).
    SELECT 'FLD-37',
           'diagnoses: visit without exactly one primary diagnosis (contradiction)',
           count(*)
    FROM (SELECT encounter_id FROM diagnoses
          GROUP BY encounter_id HAVING count(*) FILTER (WHERE is_primary) <> 1) x

    UNION ALL
    -- What: counts diagnoses dated outside their visit's admission-discharge dates.
    -- Why:  diagnoses: same count as DIA-10; all sit on visits with reversed dates (ENC-10).
    SELECT 'FLD-38',
           'diagnoses: diagnosed outside the visit dates (contradiction)',
           count(*)
    FROM diagnoses d
    JOIN encounters e ON e.encounter_id = d.encounter_id
    WHERE d.diagnosed_at < e.admission_date OR d.diagnosed_at > e.discharge_date
) AS summary
ORDER BY check_id;

-- -------------------------------------------------------------------------------------
-- Result 2: signal tests (two fields that should be related; are they?)
-- -------------------------------------------------------------------------------------

-- What: for every pair under test, the crosstab statistics: rows tested, number of groups and
--       categories, chi-square, Cramer's V, the largest gap between a group's share and the overall
--       share (percentage points), and the verdict from the rule in the header.
-- Why:  one line per pair says whether the two fields carry information about each other.
WITH
-- What: the first-name reference list with the sex each name implies.
-- Why:  evidence for FLD-01/02: if the sex column means anything, men's names should sit under M.
name_sex (first_name, implied_sex) AS (
    VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
           ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
           ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
           ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
           ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
           ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
           ('Yaa', 'female'), ('Zuwera', 'female'),
           ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous')
),
-- What: every pair under test, stacked as (pair ID, group value, category value), one row per record.
-- Why:  lets one set of statistics below serve every pair, instead of repeating the maths per pair.
tested_pairs AS (
    -- What: FLD-01: sex after ISO 5218 mapping (group) against name-implied sex (male/female names only).
    -- Why:  if sex were reliable, the share of men's names would be far higher under M than under F.
    SELECT 'FLD-01' AS check_id,
           'patients: sex (ISO 5218) vs name-implied sex' AS pair,
           CASE WHEN p.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
                WHEN p.sex IN ('F', 'f', 'Female', '2') THEN 'F'
                ELSE 'Unknown' END AS group_value,
           ns.implied_sex AS category_value
    FROM patients p
    JOIN name_sex ns ON ns.first_name = initcap(lower(trim(p.first_name)))
    WHERE ns.implied_sex IN ('male', 'female')

    UNION ALL
    -- What: FLD-02: each raw sex spelling (group) against name-implied sex.
    -- Why:  checks no single spelling (e.g. '1' or 'Male') carries the signal the mapped value lacks.
    SELECT 'FLD-02',
           'patients: raw sex spelling vs name-implied sex',
           coalesce(p.sex, '(blank)'),
           ns.implied_sex
    FROM patients p
    JOIN name_sex ns ON ns.first_name = initcap(lower(trim(p.first_name)))
    WHERE ns.implied_sex IN ('male', 'female')

    UNION ALL
    -- What: FLD-04: city (group) against region (category).
    -- Why:  if region followed city, each city's patients would sit almost entirely in one region.
    SELECT 'FLD-04',
           'patients: city vs region',
           p.city,
           p.region
    FROM patients p

    UNION ALL
    -- What: FLD-07: visit specialty Paediatrics or not (group) against patient under 18 or not (category).
    -- Why:  if specialty and birth date were both right, Paediatrics visits would be mostly children.
    SELECT 'FLD-07',
           'patients/encounters: Paediatrics visit vs patient under 18',
           CASE WHEN s.specialty_name = 'Paediatrics' THEN 'Paediatrics' ELSE 'other specialties' END,
           CASE WHEN (e.admission_date - p.date_of_birth) / 365.25 < 18 THEN 'under 18' ELSE '18 and over' END
    FROM encounters e
    JOIN patients p    ON p.patient_id   = e.patient_id
    JOIN specialties s ON s.specialty_id = e.specialty_id

    UNION ALL
    -- What: FLD-09: provider specialty (group) against current department name (category).
    -- Why:  should be a perfect match (V = 1): a positive control showing the test detects real links.
    SELECT 'FLD-09',
           'providers: specialty vs current department name',
           s.specialty_name,
           d.department_name
    FROM providers p
    JOIN specialties s ON s.specialty_id  = p.specialty_id
    JOIN departments d ON d.department_id = p.department_id

    UNION ALL
    -- What: FLD-11: active flag (group) against having visits in the last 30 days (category).
    -- Why:  if "active" meant working, inactive providers would have no recent visits.
    SELECT 'FLD-11',
           'providers: active flag vs visits in the last 30 days',
           CASE WHEN p.active THEN 'active' ELSE 'inactive' END,
           CASE WHEN EXISTS (SELECT 1 FROM encounters e
                             WHERE e.provider_id = p.provider_id
                               AND e.admission_date >= (SELECT max(admission_date) - 29 FROM encounters))
                THEN 'recent visits' ELSE 'no recent visits' END
    FROM providers p

    UNION ALL
    -- What: FLD-15: provider's current department (group) against the department recorded on the visit
    --       (category), for visits from 2025-07-01 by known providers.
    -- Why:  if the visit's department is reliable it should mostly follow the provider's department.
    SELECT 'FLD-15',
           'providers/encounters: current department vs visit department (from 2025-07-01)',
           p.department_id::text,
           e.department_id::text
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL

    UNION ALL
    -- What: FLD-16: visit type (group) against length-of-stay band (category), closed visits with a
    --       non-negative stay.
    -- Why:  visit type should decide how long a stay lasts (outpatient same-day, inpatient longer).
    SELECT 'FLD-16',
           'encounters: visit type vs length of stay',
           visit_type,
           CASE WHEN discharge_date - admission_date = 0 THEN '0 days'
                WHEN discharge_date - admission_date <= 2 THEN '1-2 days'
                WHEN discharge_date - admission_date <= 5 THEN '3-5 days'
                ELSE '6+ days' END
    FROM encounters
    WHERE discharge_date >= admission_date

    UNION ALL
    -- What: FLD-17: emergency vs inpatient only (group) against length-of-stay band (category).
    -- Why:  emergency stays should be shorter than inpatient ones; tests whether the two labels differ at all.
    SELECT 'FLD-17',
           'encounters: emergency vs inpatient length of stay',
           visit_type,
           CASE WHEN discharge_date - admission_date = 0 THEN '0 days'
                WHEN discharge_date - admission_date <= 2 THEN '1-2 days'
                WHEN discharge_date - admission_date <= 5 THEN '3-5 days'
                ELSE '6+ days' END
    FROM encounters
    WHERE discharge_date >= admission_date AND visit_type IN ('emergency', 'inpatient')

    UNION ALL
    -- What: FLD-19: visit type (group) against admission source (category).
    -- Why:  emergencies should arrive by ambulance far more often than clinic visits.
    SELECT 'FLD-19',
           'encounters: visit type vs admission source',
           visit_type,
           admission_source
    FROM encounters

    UNION ALL
    -- What: FLD-21: visit type (group) against discharge disposition (category).
    -- Why:  deaths, transfers and planned returns should cluster in inpatient and emergency visits.
    SELECT 'FLD-21',
           'encounters: visit type vs discharge disposition',
           visit_type,
           discharge_disposition
    FROM encounters

    UNION ALL
    -- What: FLD-23: visit specialty (group) against provider specialty (category), known providers.
    -- Why:  the front-end copy should follow the provider almost exactly.
    SELECT 'FLD-23',
           'encounters: visit specialty vs provider specialty',
           e.specialty_id::text,
           p.specialty_id::text
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id

    UNION ALL
    -- What: FLD-25: visit specialty (group) against the visit's department name (category), from 2025-07-01.
    -- Why:  a visit should take place in its specialty's department.
    SELECT 'FLD-25',
           'encounters: visit specialty vs department name (from 2025-07-01)',
           s.specialty_name,
           d.department_name
    FROM encounters e
    JOIN departments d ON d.department_id = e.department_id
    JOIN specialties s ON s.specialty_id  = e.specialty_id

    UNION ALL
    -- What: FLD-27: whether the patient's previous visit ended 'transferred' (group) against whether this
    --       visit arrived as a 'transfer' (category), for visits that have a previous visit.
    -- Why:  if both fields were reliable, transfer arrivals would follow transfer discharges.
    SELECT 'FLD-27',
           'encounters: previous visit ended transferred vs arrival as transfer',
           CASE WHEN previous_disposition = 'transferred' THEN 'previous ended transferred'
                ELSE 'previous ended otherwise' END,
           CASE WHEN admission_source = 'transfer' THEN 'arrived as transfer' ELSE 'arrived otherwise' END
    FROM (SELECT e.admission_source,
                 lag(e.discharge_disposition) OVER (PARTITION BY e.patient_id
                                                    ORDER BY e.admission_date, e.encounter_id) AS previous_disposition
          FROM encounters e) x
    WHERE previous_disposition IS NOT NULL

    UNION ALL
    -- What: FLD-29: clean code (group) against description (category), one row per distinct
    --       visit-and-code (so copied rows count once).
    -- Why:  should be a perfect match (V = 1): a positive control for the diagnosis columns.
    SELECT 'FLD-29',
           'diagnoses: clean code vs description',
           clean_code,
           icd10_description
    FROM (SELECT DISTINCT d.encounter_id,
                 CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                      THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                      ELSE d.icd10_code END AS clean_code,
                 d.icd10_description
          FROM diagnoses d) x

    UNION ALL
    -- What: FLD-32: female-only codes (O80, C50.911) vs all other codes (group) against the patient's
    --       name-implied sex (category), male and female names only; one row per visit-and-code.
    -- Why:  sex itself is noise (FLD-01), so names are the independent evidence: if the codes respected
    --       the patient, female-only codes would rarely land on patients with men's names.
    SELECT 'FLD-32',
           'diagnoses: female-only codes vs name-implied sex',
           CASE WHEN x.clean_code IN ('O80', 'C50.911') THEN 'female-only code' ELSE 'other codes' END,
           ns.implied_sex
    FROM (SELECT DISTINCT d.encounter_id,
                 CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                      THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                      ELSE d.icd10_code END AS clean_code
          FROM diagnoses d) x
    JOIN encounters e ON e.encounter_id = x.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id
    JOIN name_sex ns  ON ns.first_name  = initcap(lower(trim(p.first_name)))
    WHERE ns.implied_sex IN ('male', 'female')

    UNION ALL
    -- What: FLD-35: age-specific codes (Z38.00 newborn, O80 delivery) vs all other codes (group) against
    --       the patient's age band at admission (category); one row per visit-and-code.
    -- Why:  if codes respected age, Z38.00 would sit almost entirely under 1 and O80 between 15 and 50.
    SELECT 'FLD-35',
           'diagnoses: age-specific codes vs patient age band',
           CASE WHEN x.clean_code = 'Z38.00' THEN 'Z38.00 newborn'
                WHEN x.clean_code = 'O80'    THEN 'O80 delivery'
                ELSE 'other codes' END,
           CASE WHEN (e.admission_date - p.date_of_birth) / 365.25 < 1  THEN 'under 1'
                WHEN (e.admission_date - p.date_of_birth) / 365.25 < 15 THEN '1-14'
                WHEN (e.admission_date - p.date_of_birth) / 365.25 < 50 THEN '15-49'
                ELSE '50 and over' END
    FROM (SELECT DISTINCT d.encounter_id,
                 CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                      THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                      ELSE d.icd10_code END AS clean_code
          FROM diagnoses d) x
    JOIN encounters e ON e.encounter_id = x.encounter_id
    JOIN patients p   ON p.patient_id   = e.patient_id

    UNION ALL
    -- What: FLD-36: clean code (group) against visit type (category); one row per visit-and-code.
    -- Why:  appendicitis, femur fracture or heart failure should lean inpatient or emergency; chest pain
    --       and hypertension outpatient. No difference means codes ignore the kind of visit.
    SELECT 'FLD-36',
           'diagnoses: code vs visit type',
           x.clean_code,
           e.visit_type
    FROM (SELECT DISTINCT d.encounter_id,
                 CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                      THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                      ELSE d.icd10_code END AS clean_code
          FROM diagnoses d) x
    JOIN encounters e ON e.encounter_id = x.encounter_id
),
-- What: the observed count in each crosstab cell.
-- Why:  the "O" in chi-square.
cells AS (
    SELECT check_id, group_value, category_value, count(*) AS observed
    FROM tested_pairs
    GROUP BY check_id, group_value, category_value
),
-- What: row totals (per group), column totals (per category) and the grand total, per pair.
-- Why:  needed for each cell's expected count and for the shares.
group_totals    AS (SELECT check_id, group_value,    sum(observed) AS group_n    FROM cells GROUP BY 1, 2),
category_totals AS (SELECT check_id, category_value, sum(observed) AS category_n FROM cells GROUP BY 1, 2),
pair_totals     AS (SELECT check_id, sum(observed) AS total_n FROM cells GROUP BY 1),
-- What: every group x category cell (including empty ones, counted as 0) with observed and expected
--       counts; expected = group total x category total / grand total.
-- Why:  chi-square must include empty cells, which a plain GROUP BY would leave out.
grid AS (
    SELECT g.check_id, g.group_value, c.category_value,
           g.group_n, c.category_n, t.total_n,
           coalesce(x.observed, 0)                           AS observed,
           g.group_n::numeric * c.category_n / t.total_n     AS expected
    FROM group_totals g
    JOIN category_totals c ON c.check_id = g.check_id
    JOIN pair_totals t     ON t.check_id = g.check_id
    LEFT JOIN cells x      ON x.check_id = g.check_id
                          AND x.group_value = g.group_value
                          AND x.category_value = c.category_value
),
-- What: per pair, chi-square (sum of (observed - expected)^2 / expected) and the largest gap between
--       a group's share of a category and that category's overall share, in percentage points.
-- Why:  the two numbers the "no signal" rule uses.
stats AS (
    SELECT check_id,
           max(total_n)                                                   AS rows_tested,
           count(DISTINCT group_value)                                    AS groups,
           count(DISTINCT category_value)                                 AS categories,
           sum((observed - expected) ^ 2 / expected)                      AS chi_square,
           max(abs(100.0 * observed / group_n - 100.0 * category_n / total_n)) AS max_deviation_pp
    FROM grid
    GROUP BY check_id
)
-- (Cramer's V needs at least 2 groups and 2 categories; a pair where one side has a single value is
--  reported as "not testable" instead of dividing by zero.)
SELECT s.check_id,
       p.pair,
       s.rows_tested,
       s.groups,
       s.categories,
       round(s.chi_square, 1)                                                          AS chi_square,
       round(sqrt(s.chi_square
                  / (s.rows_tested * nullif(least(s.groups, s.categories) - 1, 0))), 4) AS cramers_v,
       round(s.max_deviation_pp, 2)                                                    AS max_deviation_pp,
       CASE WHEN least(s.groups, s.categories) < 2
            THEN 'not testable (one side has a single value)'
            WHEN sqrt(s.chi_square / (s.rows_tested * (least(s.groups, s.categories) - 1))) < 0.05
             AND s.max_deviation_pp <= 3
            THEN 'no signal (unreliable)'
            ELSE 'signal' END                                                          AS verdict
FROM stats s
JOIN (SELECT DISTINCT check_id, pair FROM tested_pairs) p ON p.check_id = s.check_id
ORDER BY s.check_id;

-- -------------------------------------------------------------------------------------
-- Crosstabs behind the signal tests
-- -------------------------------------------------------------------------------------

-- What: FLD-01/02 crosstab: for each raw sex spelling and its ISO 5218 mapping, the patients with a
--       male name, a female name, and the share of male names.
-- Why:  shows the share of men's names is about the same under every sex code.
SELECT coalesce(p.sex, '(blank)') AS sex_raw,
       CASE WHEN p.sex IN ('M', 'm', 'Male', '1')   THEN 'M'
            WHEN p.sex IN ('F', 'f', 'Female', '2') THEN 'F'
            ELSE 'Unknown' END                                     AS sex_iso5218,
       count(*) FILTER (WHERE ns.implied_sex = 'male')             AS male_names,
       count(*) FILTER (WHERE ns.implied_sex = 'female')           AS female_names,
       count(*) FILTER (WHERE ns.implied_sex = 'ambiguous')        AS ambiguous_names,
       round(100.0 * count(*) FILTER (WHERE ns.implied_sex = 'male')
             / count(*) FILTER (WHERE ns.implied_sex IN ('male', 'female')), 1) AS pct_male_names
FROM patients p
JOIN (VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
             ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
             ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
             ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
             ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
             ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
             ('Yaa', 'female'), ('Zuwera', 'female'),
             ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous'))
     AS ns (first_name, implied_sex)
  ON ns.first_name = initcap(lower(trim(p.first_name)))
GROUP BY 1, 2
ORDER BY 2, 1;

-- What: FLD-04 crosstab: for each city, the share of its patients in its own (correct) region and the
--       smallest and largest share in any one region.
-- Why:  if region followed city the "own region" share would be near 100%; about 10% means 1 in 10 regions.
WITH city_region (city, region) AS (
    VALUES ('Accra', 'Greater Accra'), ('Tema', 'Greater Accra'), ('Kumasi', 'Ashanti'),
           ('Tamale', 'Northern'), ('Takoradi', 'Western'), ('Cape Coast', 'Central'), ('Ho', 'Volta')
),
per_region AS (
    SELECT p.city, p.region, count(*) AS patients,
           100.0 * count(*) / sum(count(*)) OVER (PARTITION BY p.city) AS pct_of_city
    FROM patients p
    GROUP BY p.city, p.region
)
SELECT pr.city,
       sum(pr.patients)                                                     AS patients,
       cr.region                                                            AS correct_region,
       round(max(pr.pct_of_city) FILTER (WHERE pr.region = cr.region), 1)   AS pct_in_correct_region,
       round(min(pr.pct_of_city), 1)                                        AS lowest_pct_any_region,
       round(max(pr.pct_of_city), 1)                                        AS highest_pct_any_region,
       count(DISTINCT pr.region)                                            AS regions_seen
FROM per_region pr
JOIN city_region cr ON cr.city = pr.city
GROUP BY pr.city, cr.region
ORDER BY pr.city;

-- What: FLD-06/07 crosstab: visits by Paediatrics or not, and patient under 18 or not, with the
--       share of children.
-- Why:  if Paediatrics treated children, its share of under-18s would be far above the other specialties'.
SELECT CASE WHEN s.specialty_name = 'Paediatrics' THEN 'Paediatrics' ELSE 'other specialties' END AS specialty,
       count(*)                                                                      AS visits,
       count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 < 18)    AS under_18,
       count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 >= 18)   AS aged_18_and_over,
       round(100.0 * count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 < 18)
             / count(*), 1)                                                          AS pct_under_18
FROM encounters e
JOIN patients p    ON p.patient_id   = e.patient_id
JOIN specialties s ON s.specialty_id = e.specialty_id
GROUP BY 1
ORDER BY 1;

-- What: FLD-10/11 crosstab: providers by active flag and whether they had visits in the last 30 days.
-- Why:  shows "inactive" providers are as busy at the end of the data as active ones.
SELECT CASE WHEN p.active THEN 'active' ELSE 'inactive' END AS status,
       count(*)                                             AS providers,
       count(*) FILTER (WHERE recent.visits > 0)            AS with_recent_visits,
       round(avg(recent.visits), 1)                         AS avg_visits_last_30_days
FROM providers p
CROSS JOIN LATERAL (
    SELECT count(*) AS visits
    FROM encounters e
    WHERE e.provider_id = p.provider_id
      AND e.admission_date >= (SELECT max(admission_date) - 29 FROM encounters)
) recent
GROUP BY 1
ORDER BY 1;

-- What: FLD-14/15 summary: of the visits from 2025-07-01 by known providers, how many are in the
--       provider's current department, and how many providers ever appear in another department.
-- Why:  a high match rate means the visit's department is reliable; the mismatches are the move evidence.
SELECT count(*)                                                        AS visits_with_department,
       count(*) FILTER (WHERE e.department_id = p.department_id)       AS in_current_department,
       round(100.0 * count(*) FILTER (WHERE e.department_id = p.department_id) / count(*), 1)
                                                                       AS pct_in_current_department,
       count(DISTINCT p.provider_id) FILTER (WHERE e.department_id <> p.department_id)
                                                                       AS providers_seen_elsewhere,
       count(*) FILTER (WHERE e.department_id <> p.department_id
                          AND d_visit.hospital_id <> d_now.hospital_id) AS mismatches_in_other_hospital
FROM encounters e
JOIN providers p         ON p.provider_id         = e.provider_id
JOIN departments d_now   ON d_now.department_id   = p.department_id
JOIN departments d_visit ON d_visit.department_id = e.department_id
WHERE e.department_id IS NOT NULL;

-- What: FLD-16/17 crosstab: share of each visit type's closed visits in each length-of-stay band, with
--       the average stay.
-- Why:  shows outpatient visits are always same-day, while emergency and inpatient stays look identical.
SELECT visit_type,
       count(*)                                                                         AS closed_visits,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date = 0) / count(*), 1)        AS pct_0_days,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date BETWEEN 1 AND 2) / count(*), 1) AS pct_1_2_days,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date BETWEEN 3 AND 5) / count(*), 1) AS pct_3_5_days,
       round(100.0 * count(*) FILTER (WHERE discharge_date - admission_date >= 6) / count(*), 1)       AS pct_6_plus_days,
       round(avg(discharge_date - admission_date), 2)                                   AS avg_days
FROM encounters
WHERE discharge_date >= admission_date
GROUP BY visit_type
ORDER BY visit_type;

-- What: FLD-18/19 crosstab: share of each visit type arriving by each admission source.
-- Why:  shows whether emergencies arrive by ambulance more often than clinic visits do.
SELECT visit_type,
       count(*)                                                                               AS visits,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'ambulance') / count(*), 1)    AS pct_ambulance,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'walk_in')   / count(*), 1)    AS pct_walk_in,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'referral')  / count(*), 1)    AS pct_referral,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'transfer')  / count(*), 1)    AS pct_transfer,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'clinic')    / count(*), 1)    AS pct_clinic
FROM encounters
GROUP BY visit_type
ORDER BY visit_type;

-- What: FLD-20/21 crosstab: share of each visit type ending in each disposition.
-- Why:  shows whether deaths, transfers and planned returns cluster where they should.
SELECT visit_type,
       count(*)                                                                                       AS visits,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'home')                / count(*), 1) AS pct_home,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'home_health')         / count(*), 1) AS pct_home_health,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'transferred')         / count(*), 1) AS pct_transferred,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'against_advice')      / count(*), 1) AS pct_against_advice,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'planned_readmission') / count(*), 1) AS pct_planned_readmission,
       round(100.0 * count(*) FILTER (WHERE discharge_disposition = 'expired')             / count(*), 1) AS pct_expired
FROM encounters
GROUP BY visit_type
ORDER BY visit_type;

-- What: FLD-22 to FLD-25 summary: how often the visit's specialty matches the provider's specialty and
--       the department's name.
-- Why:  a high match rate means the visit specialty is mostly reliable; the mismatches are the exceptions.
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

-- What: FLD-26/27 crosstab: arrivals as 'transfer' after a previous visit that ended 'transferred' or
--       otherwise, overall and within 1 day.
-- Why:  shows whether transfer arrivals follow transfer discharges at all.
SELECT CASE WHEN previous_disposition = 'transferred' THEN 'previous ended transferred'
            ELSE 'previous ended otherwise' END                                       AS previous_visit,
       count(*)                                                                       AS visits,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'transfer') / count(*), 1) AS pct_arrived_as_transfer,
       count(*) FILTER (WHERE admission_date - previous_discharge BETWEEN 0 AND 1)    AS within_1_day,
       round(100.0 * count(*) FILTER (WHERE admission_source = 'transfer'
                                        AND admission_date - previous_discharge BETWEEN 0 AND 1)
             / nullif(count(*) FILTER (WHERE admission_date - previous_discharge BETWEEN 0 AND 1), 0), 1)
                                                                                      AS pct_transfer_within_1_day
FROM (SELECT e.admission_date, e.admission_source,
             lag(e.discharge_disposition) OVER w AS previous_disposition,
             lag(e.discharge_date)        OVER w AS previous_discharge
      FROM encounters e
      WINDOW w AS (PARTITION BY e.patient_id ORDER BY e.admission_date, e.encounter_id)) x
WHERE previous_disposition IS NOT NULL
GROUP BY 1
ORDER BY 1;

-- What: FLD-32 crosstab: share of men's names among patients with a female-only code vs other codes.
-- Why:  shows whether delivery and female breast cancer land on men's names as often as anything else.
WITH name_sex (first_name, implied_sex) AS (
    VALUES ('Daniel', 'male'), ('Emmanuel', 'male'), ('Fiifi', 'male'), ('Ibrahim', 'male'),
           ('Kofi', 'male'), ('Kojo', 'male'), ('Kwaku', 'male'), ('Kwame', 'male'),
           ('Kwesi', 'male'), ('Samuel', 'male'), ('Yaw', 'male'),
           ('Abena', 'female'), ('Adjoa', 'female'), ('Adwoa', 'female'), ('Akosua', 'female'),
           ('Akua', 'female'), ('Ama', 'female'), ('Comfort', 'female'), ('Efua', 'female'),
           ('Esi', 'female'), ('Grace', 'female'), ('Patience', 'female'), ('Rita', 'female'),
           ('Yaa', 'female'), ('Zuwera', 'female'),
           ('Naa', 'ambiguous'), ('Nana', 'ambiguous'), ('Selorm', 'ambiguous')
),
visit_codes AS (
    SELECT DISTINCT d.encounter_id,
           CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                ELSE d.icd10_code END AS clean_code
    FROM diagnoses d
)
SELECT CASE WHEN vc.clean_code IN ('O80', 'C50.911') THEN vc.clean_code ELSE 'other codes' END AS code,
       count(*) FILTER (WHERE ns.implied_sex = 'male')   AS male_names,
       count(*) FILTER (WHERE ns.implied_sex = 'female') AS female_names,
       round(100.0 * count(*) FILTER (WHERE ns.implied_sex = 'male')
             / count(*) FILTER (WHERE ns.implied_sex IN ('male', 'female')), 1) AS pct_male_names
FROM visit_codes vc
JOIN encounters e ON e.encounter_id = vc.encounter_id
JOIN patients p   ON p.patient_id   = e.patient_id
JOIN name_sex ns  ON ns.first_name  = initcap(lower(trim(p.first_name)))
GROUP BY 1
ORDER BY 1;

-- What: FLD-35 crosstab: age-band shares for Z38.00, O80 and all other codes.
-- Why:  shows whether newborn and delivery codes sit at the ages they belong to.
WITH visit_codes AS (
    SELECT DISTINCT d.encounter_id,
           CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                ELSE d.icd10_code END AS clean_code
    FROM diagnoses d
)
SELECT CASE WHEN vc.clean_code IN ('Z38.00', 'O80') THEN vc.clean_code ELSE 'other codes' END AS code,
       count(*) AS visit_codes,
       round(100.0 * count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 < 1)  / count(*), 1) AS pct_under_1,
       round(100.0 * count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 >= 1
                                        AND (e.admission_date - p.date_of_birth) / 365.25 < 15) / count(*), 1) AS pct_1_14,
       round(100.0 * count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 >= 15
                                        AND (e.admission_date - p.date_of_birth) / 365.25 < 50) / count(*), 1) AS pct_15_49,
       round(100.0 * count(*) FILTER (WHERE (e.admission_date - p.date_of_birth) / 365.25 >= 50) / count(*), 1) AS pct_50_plus
FROM visit_codes vc
JOIN encounters e ON e.encounter_id = vc.encounter_id
JOIN patients p   ON p.patient_id   = e.patient_id
GROUP BY 1
ORDER BY 1;

-- What: FLD-36 crosstab: for each condition, the share of its visits that are inpatient, emergency and
--       outpatient.
-- Why:  shows whether acute conditions (appendicitis, fracture, stroke) lean towards inpatient care.
WITH visit_codes AS (
    SELECT DISTINCT d.encounter_id,
           CASE WHEN d.icd10_code !~ '\.' AND length(d.icd10_code) > 3
                THEN left(d.icd10_code, 3) || '.' || substr(d.icd10_code, 4)
                ELSE d.icd10_code END AS clean_code,
           d.icd10_description
    FROM diagnoses d
)
SELECT vc.clean_code,
       min(vc.icd10_description) AS description,
       count(*)                  AS visits,
       round(100.0 * count(*) FILTER (WHERE e.visit_type = 'inpatient')  / count(*), 1) AS pct_inpatient,
       round(100.0 * count(*) FILTER (WHERE e.visit_type = 'emergency')  / count(*), 1) AS pct_emergency,
       round(100.0 * count(*) FILTER (WHERE e.visit_type = 'outpatient') / count(*), 1) AS pct_outpatient
FROM visit_codes vc
JOIN encounters e ON e.encounter_id = vc.encounter_id
GROUP BY vc.clean_code
ORDER BY vc.clean_code;
