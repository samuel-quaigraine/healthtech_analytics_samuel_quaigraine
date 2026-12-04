-- =====================================================================================
-- File:    findings/providers/providers_profile.sql
-- Purpose: Describe every column of clinical.providers (nulls, distinct values, range,
--          most common value) and break down the low-cardinality columns.
-- Access:  Read-only. Only SELECTs; nothing in the database is changed.
-- Run:     ./scripts/psql.sh findings/providers/providers_profile.sql
-- Output:  findings/output/providers_profile.txt (feeds findings/providers/README.md)
-- =====================================================================================

-- What: tells psql to look for tables in the clinical schema first.
-- Why:  lets the queries below say "providers" instead of "clinical.providers".
SET search_path TO clinical, public;

-- What: one result row per column: data type, row count, blanks, distinct values, repeats,
--       smallest and largest value, and the most frequent value with how often it occurs.
-- Why:  the column table in README.md is built from this output, never typed from memory.
--       "repeated_rows" = filled-in rows that reuse a value already seen (filled rows minus distinct values);
--       "most_common" ties are broken by the smallest value.
--
-- What: profile of provider_id, the provider's identifier.
-- Why:  encounters and procedures point to it, so it must never be blank or reused.
SELECT 'provider_id'                                   AS column_name,
       pg_typeof(min(provider_id))::text               AS data_type,
       count(*)                                        AS total_rows,
       count(*) - count(provider_id)                   AS null_rows,
       count(DISTINCT provider_id)                     AS distinct_values,
       count(provider_id) - count(DISTINCT provider_id) AS repeated_rows,
       min(provider_id)::text                          AS min_value,
       max(provider_id)::text                          AS max_value,
       (SELECT provider_id || ' (' || count(*) || ')' FROM providers
         WHERE provider_id IS NOT NULL GROUP BY provider_id
         ORDER BY count(*) DESC, provider_id LIMIT 1)  AS most_common
FROM providers
UNION ALL
-- What: profile of full_name.
-- Why:  repeated names may be duplicate records or different people with the same name (PRO-01, PRO-02).
--       Min and max are name lengths and "most common" is a count only, so no staff name is printed.
SELECT 'full_name',
       pg_typeof(min(full_name))::text,
       count(*),
       count(*) - count(full_name),
       count(DISTINCT full_name),
       count(full_name) - count(DISTINCT full_name),
       min(length(full_name)) || ' characters',
       max(length(full_name)) || ' characters',
       (SELECT 'one name used ' || count(*) || ' times' FROM providers
         WHERE full_name IS NOT NULL GROUP BY full_name
         ORDER BY count(*) DESC, full_name LIMIT 1)
FROM providers
UNION ALL
-- What: profile of specialty_id.
-- Why:  the provider's specialty is one candidate for "which specialty" in Q1, Q3 and Q4.
SELECT 'specialty_id',
       pg_typeof(min(specialty_id))::text,
       count(*),
       count(*) - count(specialty_id),
       count(DISTINCT specialty_id),
       count(specialty_id) - count(DISTINCT specialty_id),
       min(specialty_id)::text,
       max(specialty_id)::text,
       (SELECT specialty_id || ' (' || count(*) || ')' FROM providers
         WHERE specialty_id IS NOT NULL GROUP BY specialty_id
         ORDER BY count(*) DESC, specialty_id LIMIT 1)
FROM providers
UNION ALL
-- What: profile of department_id (the provider's CURRENT department only).
-- Why:  the compliance requirement is department history; this column holds only today's value.
SELECT 'department_id',
       pg_typeof(min(department_id))::text,
       count(*),
       count(*) - count(department_id),
       count(DISTINCT department_id),
       count(department_id) - count(DISTINCT department_id),
       min(department_id)::text,
       max(department_id)::text,
       (SELECT department_id || ' (' || count(*) || ')' FROM providers
         WHERE department_id IS NOT NULL GROUP BY department_id
         ORDER BY count(*) DESC, department_id LIMIT 1)
FROM providers
UNION ALL
-- What: profile of npi (National Provider Identifier, a 10-digit licence number).
-- Why:  a real NPI would let us tell same-name providers apart; PRO-03 tests whether these are real.
SELECT 'npi',
       pg_typeof(min(npi))::text,
       count(*),
       count(*) - count(npi),
       count(DISTINCT npi),
       count(npi) - count(DISTINCT npi),
       min(npi),
       max(npi),
       (SELECT npi || ' (' || count(*) || ')' FROM providers
         WHERE npi IS NOT NULL GROUP BY npi
         ORDER BY count(*) DESC, npi LIMIT 1)
FROM providers
UNION ALL
-- What: profile of active (true = currently active). min/max shown as text: false < true.
-- Why:  tempting as a report filter; PRO-07 tests whether it matches real activity.
SELECT 'active',
       pg_typeof(bool_and(active))::text,
       count(*),
       count(*) - count(active),
       count(DISTINCT active),
       count(active) - count(DISTINCT active),
       min(active::text),
       max(active::text),
       (SELECT active || ' (' || count(*) || ')' FROM providers
         WHERE active IS NOT NULL GROUP BY active
         ORDER BY count(*) DESC, active LIMIT 1)
FROM providers
UNION ALL
-- What: profile of hired_at, the provider's hire date.
-- Why:  a provider seen before being hired would point to a wrong date or a wrong provider ID (PRO-12).
SELECT 'hired_at',
       pg_typeof(min(hired_at))::text,
       count(*),
       count(*) - count(hired_at),
       count(DISTINCT hired_at),
       count(hired_at) - count(DISTINCT hired_at),
       min(hired_at)::text,
       max(hired_at)::text,
       (SELECT hired_at || ' (' || count(*) || ')' FROM providers
         WHERE hired_at IS NOT NULL GROUP BY hired_at
         ORDER BY count(*) DESC, hired_at LIMIT 1)
FROM providers;

-- What: counts providers by the active flag.
-- Why:  value breakdown for the only column with 10 or fewer distinct values.
SELECT active, count(*) AS providers
FROM providers
GROUP BY active
ORDER BY active;

-- What: counts providers by the title at the start of their name (the text before the first space).
-- Why:  hospitals usually record nurses and physician assistants as providers too; titles show who is really here.
SELECT split_part(full_name, ' ', 1) AS title, count(*) AS providers
FROM providers
GROUP BY 1
ORDER BY 2 DESC;

-- What: counts providers by year of hire.
-- Why:  shows the hire dates are spread out and all well before the data window (Sep 2024 to Aug 2026).
SELECT extract(year FROM hired_at)::int AS hire_year, count(*) AS providers
FROM providers
GROUP BY 1
ORDER BY 1;
