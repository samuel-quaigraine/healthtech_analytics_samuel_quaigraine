-- =====================================================================================
-- File:    reporting/refresh/provider_changes.sql
-- Purpose: The nightly Type 2 change check: when a provider's department or specialty in clinical
--          differs from their open row, close that row and open a new one; add new providers.
-- Access:  READS clinical (SELECT only); WRITES reporting.dim_provider. Temporary tables vanish at the
--          end of the session.
-- Run:     through reporting/refresh/refresh.sql, inside its transaction (needs the psql variables
--          as_of and last_data_through).
-- Design:  ADR 0004 section 5. The change is dated by the provider's first visit recorded in the new
--          department since the last successful run (the visits show when the move happened), or by the
--          run date if there is no such visit. Running it twice changes nothing the second time.
-- =====================================================================================

-- What: every provider's current department, hospital and specialty as clinical holds them now.
-- Why:  compared with each provider's open row below.
CREATE TEMP TABLE provider_now AS
SELECT p.provider_id, p.full_name, p.npi,
       p.department_id, d.department_name, d.hospital_name,
       p.specialty_id, s.specialty_name
FROM clinical.providers p
LEFT JOIN clinical.departments d ON d.department_id = p.department_id
LEFT JOIN clinical.specialties s ON s.specialty_id  = p.specialty_id;

-- What: providers whose department or specialty differs from their open row, with the date of the change:
--       their first visit in the new department admitted after the data the last successful run saw,
--       else the run date; never earlier than the day after the open row started.
-- Why:  IS DISTINCT FROM (not <>) also catches a change to or from an empty value; dating by the
--       visits keeps a missed night from dating the move late (ADR 0004).
CREATE TEMP TABLE provider_changes AS
WITH
-- What: each provider's first visit per department since the last successful run's data.
-- Why:  the earliest evidence that the provider was working in a department.
first_visit AS (
    SELECT provider_id, department_id, min(admission_date) AS first_date
    FROM clinical.encounters
    WHERE admission_date > :'last_data_through'::date
    GROUP BY provider_id, department_id
)
SELECT d.provider_key,
       n.*,
       greatest(d.valid_from + 1, coalesce(fv.first_date, :'as_of'::date)) AS change_date
FROM reporting.dim_provider d
JOIN provider_now n       ON n.provider_id = d.provider_id
LEFT JOIN first_visit fv  ON fv.provider_id = n.provider_id AND fv.department_id = n.department_id
WHERE d.is_current
  AND (d.department_id IS DISTINCT FROM n.department_id
    OR d.specialty_id  IS DISTINCT FROM n.specialty_id);

-- What: step 1, closes the open row of every changed provider: it now ends the day before the change.
-- Why:  the old period stays in the table, so past visits keep their department (Type 2, never overwrite).
UPDATE reporting.dim_provider d
SET valid_to   = c.change_date - 1,
    is_current = false
FROM provider_changes c
WHERE d.provider_key = c.provider_key;

-- What: step 2, opens a new row from the change date for every changed provider.
-- Why:  visits from that date on are reported in the new department and specialty.
INSERT INTO reporting.dim_provider (provider_id, full_name, npi, department_id, department_name, hospital_name,
                                    specialty_id, specialty_name, valid_from, valid_to, is_current, history_basis)
SELECT provider_id, full_name, npi, department_id, department_name, hospital_name,
       specialty_id, specialty_name, change_date, DATE '9999-12-31', true, 'recorded'
FROM provider_changes;

-- What: adds brand-new providers (no row at all yet) with one open row covering all dates.
-- Why:  their visits need a row to point at; there is no earlier history to keep.
INSERT INTO reporting.dim_provider (provider_id, full_name, npi, department_id, department_name, hospital_name,
                                    specialty_id, specialty_name, valid_from, valid_to, is_current, history_basis)
SELECT n.provider_id, n.full_name, n.npi, n.department_id, n.department_name, n.hospital_name,
       n.specialty_id, n.specialty_name, DATE '1900-01-01', DATE '9999-12-31', true, 'recorded'
FROM provider_now n
WHERE NOT EXISTS (SELECT 1 FROM reporting.dim_provider d WHERE d.provider_id = n.provider_id);

-- What: corrects names and NPIs on every row of each provider (not tracked as history).
-- Why:  a name fix is a correction, not a move (ADR 0004: name and NPI are Type 1).
UPDATE reporting.dim_provider d
SET full_name = n.full_name, npi = n.npi
FROM provider_now n
WHERE d.provider_id = n.provider_id
  AND (d.full_name IS DISTINCT FROM n.full_name OR d.npi IS DISTINCT FROM n.npi);
