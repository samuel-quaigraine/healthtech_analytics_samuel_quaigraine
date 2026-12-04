-- =====================================================================================
-- File:    reporting/queries/q3_readmissions.sql
-- Purpose: Q3 30-day readmission rate by specialty, by the rule in ADR 0006, with and without the death
--          exclusion, read from the pre-computed table C3 (readmission_index_stay). Last row: all specialties.
-- Access:  Read-only. One SELECT; nothing in the database is changed.
-- Run:     benchmarks/run_benchmark.sh healthtech_12x reporting reporting/queries/q3_readmissions.sql q3
-- Rules:   as reporting/queries/from_fact/q3_readmissions.sql (ADR 0006): inpatient index stays, judged
--          against the merged patient's next real visit 0-30 days after discharge; leaves out stays in the
--          last 30 days, planned readmissions and transfers with the next visit within a day; discharging
--          specialty at the time. Headline WITHOUT the death rules ('expired' is unreliable, ENC-24); the
--          variant WITH them beside it. C3 keeps one yes/no column per hole, so each is a filter here; it
--          is rebuilt by every refresh (ADR 0003) and gives exactly the same answer as the fact version.
-- =====================================================================================

-- What: per discharging specialty, and for all specialties together: index stays, readmissions and rate,
--       first without the death rules (headline), then with them.
-- Why:  the Q3 answer ("which specialties keep readmitting patients") on the agreed definition.
SELECT coalesce(s.specialty_name, 'All specialties')                                                   AS specialty,
       count(*)                                                                                        AS index_stays,
       count(*) FILTER (WHERE r.is_readmitted)                                                         AS readmissions,
       round(100.0 * count(*) FILTER (WHERE r.is_readmitted) / count(*), 2)                            AS readmission_rate_pct,
       count(*) FILTER (WHERE r.is_alive)                                                              AS index_stays_death_rules,
       count(*) FILTER (WHERE r.is_alive AND r.is_readmitted_death_rules)                              AS readmissions_death_rules,
       round(100.0 * count(*) FILTER (WHERE r.is_alive AND r.is_readmitted_death_rules)
             / nullif(count(*) FILTER (WHERE r.is_alive), 0), 2)                                       AS rate_with_death_rules_pct
FROM reporting.readmission_index_stay r
JOIN reporting.dim_specialty s ON s.specialty_key = r.specialty_key
WHERE r.visit_type = 'inpatient'
  AND r.is_judgeable
  AND NOT r.is_planned_readmission
  AND NOT r.is_transfer_next_day
GROUP BY GROUPING SETS ((s.specialty_name), ())
ORDER BY GROUPING(s.specialty_name), s.specialty_name;
