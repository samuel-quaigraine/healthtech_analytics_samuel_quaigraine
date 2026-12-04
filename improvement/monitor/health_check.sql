-- =====================================================================================
-- File:    improvement/monitor/health_check.sql
-- Purpose: "Can I trust today's numbers?" One table of GREEN / AMBER / RED checks on the reporting layer:
--          did the last refresh succeed, is the data fresh, is new data still arriving, is the refresh
--          getting slower, do the reports still match the detail, and did a data problem suddenly jump.
-- Access:  Read-only (SELECT on reporting and clinical); creates temporary tables only.
-- Run:     improvement/monitor/monitor.sh healthtech            (wrapper: prints the table, sets the exit code)
--          or: DB=healthtech_1x ./scripts/psql.sh improvement/monitor/health_check.sql -v now=2026-09-01
--          psql variable now (YYYY-MM-DD, '' = today): the date the freshness checks count from.
-- Design:  improvement/README.md. Thresholds are starting values, chosen from what normal looks like in
--          this data (stated per check) and meant to be tuned with the team. The reconciliation check reuses
--          reporting/checks/ (no logic copied).
-- =====================================================================================

\set ON_ERROR_STOP 1
\if :{?now}
\else
    \set now ''
\endif

-- What: runs the reporting layer's own checks (V-01..V-43) into the temporary table verify_results, without
--       printing them.
-- Why:  M-06 needs their reconciliation checks; reusing them means one definition of "the numbers add up".
\ir ../../reporting/checks/00_setup.sql
\ir ../../reporting/checks/01_visits.sql
\ir ../../reporting/checks/02_provider_history.sql
\ir ../../reporting/checks/03_patients.sql
\ir ../../reporting/checks/04_codes.sql
\ir ../../reporting/checks/05_money.sql
\ir ../../reporting/checks/06_aggregates.sql

-- What: one row per monitor check (M-01..M-12) with GREEN / AMBER / RED, what was found, what is normal and
--       what to do; then one OVERALL row with the worst status.
-- Why:  read in ten seconds before a meeting; the wrapper turns OVERALL into an exit code so cron can alert.
WITH
-- What: the date the freshness checks count from (today unless given).
-- Why:  lets the tests (and a re-check of an old day) set the clock.
params AS (
    SELECT coalesce(nullif(:'now', '')::date, current_date) AS today
),
-- What: the last successful refresh run.
-- Why:  "data as of" for every report comes from it.
last_success AS (
    SELECT * FROM reporting.refresh_log WHERE status = 'success' ORDER BY run_id DESC LIMIT 1
),
-- What: the last run that finished, whatever its result.
-- Why:  if it failed, the reports are still showing older data.
last_finished AS (
    SELECT * FROM reporting.refresh_log WHERE status IN ('success', 'failed') ORDER BY run_id DESC LIMIT 1
),
-- What: the median duration of up to 7 earlier successful runs of the same type as the last success.
-- Why:  M-05 compares the last run with its own history, so a nightly is compared with nightlies.
duration_history AS (
    SELECT count(*) AS runs,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM finished_at - started_at)) AS median_s
    FROM (SELECT r.finished_at, r.started_at
          FROM reporting.refresh_log r, last_success l
          WHERE r.status = 'success' AND r.run_type = l.run_type AND r.run_id < l.run_id
          ORDER BY r.run_id DESC LIMIT 7) earlier
),
-- What: the end of the data, and the two windows the data checks compare: the last 31 days (the nightly's
--       window) and the 91 days before it (the local "usual").
-- Why:  some problems grow naturally over time (visits after a recorded death rise over time across
--       the extract), so "recent" is compared with the months just before it, not with all history.
windows AS (
    SELECT max(admission_date) AS data_end FROM reporting.fact_encounter
),
-- What: per window, the visits and how many carry each problem flag.
-- Why:  M-08..M-12 compare the recent rate of each problem with its usual rate.
flag_rates AS (
    SELECT CASE WHEN f.admission_date > w.data_end - 31 THEN 'recent' ELSE 'usual' END AS period,
           count(*)                                      AS visits,
           count(*) FILTER (WHERE f.is_empty_visit)       AS empty_visits,
           count(*) FILTER (WHERE f.after_recorded_death) AS after_death,
           count(*) FILTER (WHERE f.unknown_provider)     AS unknown_provider,
           count(*) FILTER (WHERE f.unknown_patient)      AS unknown_patient,
           count(*) FILTER (WHERE f.dates_reversed)       AS dates_reversed
    FROM reporting.fact_encounter f, windows w
    WHERE f.admission_date > w.data_end - 31 - 91
    GROUP BY 1
),
-- What: the five data checks as (id, name, recent count, recent rate, usual rate), one row each.
-- Why:  one rule judges them all below.
drift AS (
    SELECT x.check_id, x.check_name, x.recent_n,
           100.0 * x.recent_n / nullif(r.visits, 0) AS recent_pct,
           100.0 * x.usual_n  / nullif(u.visits, 0) AS usual_pct
    FROM flag_rates r
    JOIN flag_rates u ON u.period = 'usual'
    CROSS JOIN LATERAL (VALUES
        ('M-08', 'Empty visits (no diagnosis, procedure or bill)', r.empty_visits,     u.empty_visits),
        ('M-09', 'Visits after a recorded death',                  r.after_death,      u.after_death),
        ('M-10', 'Visits by providers missing from the system',    r.unknown_provider, u.unknown_provider),
        ('M-11', 'Visits by patients missing from the system',     r.unknown_patient,  u.unknown_patient),
        ('M-12', 'Visits discharged before they were admitted',    r.dates_reversed,   u.dates_reversed)
    ) AS x (check_id, check_name, recent_n, usual_n)
    WHERE r.period = 'recent'
),
-- What: visits admitted in the 7 days before the last successful run (its run date minus 7 to minus 1), and
--       the average per 7 days over the 12 weeks before that.
-- Why:  a drop in volume means part of the clinical system stopped sending visits. Counted back from the run
--       date, not from the latest visit: if one hospital's feed stops, the latest visit (from the others)
--       still looks current, and only the volume shows the gap (tested: monitor_tests step 8).
volume AS (
    SELECT count(*) FILTER (WHERE f.admission_date >  l.as_of - 8)          AS last_week,
           count(*) FILTER (WHERE f.admission_date <= l.as_of - 8) / 12.0   AS usual_week
    FROM reporting.fact_encounter f, last_success l
    WHERE f.admission_date > l.as_of - 8 - 84
      AND f.admission_date <= l.as_of - 1
),
-- What: every check as (id, check, status, found, usual, what to do).
-- Why:  one list; the final SELECT adds the OVERALL row.
checks (check_id, check_name, status, found, usual, action) AS (
    -- What: whether the last finished refresh succeeded.
    -- Why:  a failed run leaves yesterday's data in every report.
    SELECT 'M-01', 'Last refresh succeeded',
           CASE WHEN f.status = 'success' THEN 'GREEN' ELSE 'RED' END,
           f.run_type || ' run ' || f.run_id || ': ' || f.status || ' at ' || to_char(f.finished_at, 'YYYY-MM-DD HH24:MI'),
           'success',
           CASE WHEN f.status = 'success' THEN '' ELSE 'reports still show data as of ' || l.data_through
                || '; fix and rerun (reporting/refresh/SCHEDULE.md, "When something goes wrong")' END
    FROM last_finished f, last_success l
    UNION ALL
    -- What: refresh runs still 'running' after an hour.
    -- Why:  the longest run measured is under 10 minutes (weekly, 12x); an hour means it is stuck or killed.
    SELECT 'M-02', 'No refresh stuck',
           CASE WHEN count(*) = 0 THEN 'GREEN' ELSE 'RED' END,
           count(*) || ' run(s) running for more than 1 hour',
           '0',
           CASE WHEN count(*) = 0 THEN '' ELSE 'check the refresh process; the next run closes the stuck row' END
    FROM reporting.refresh_log
    WHERE status = 'running' AND started_at < now() - interval '1 hour'
    UNION ALL
    -- What: days since the last successful refresh's run date.
    -- Why:  the promise is "data as of the end of the previous day" (ADR 0005); 2 days = one night missed.
    SELECT 'M-03', 'Refreshed recently',
           CASE WHEN p.today - l.as_of <= 1 THEN 'GREEN' WHEN p.today - l.as_of = 2 THEN 'AMBER' ELSE 'RED' END,
           (p.today - l.as_of) || ' day(s) since the last successful refresh (' || l.as_of || ')',
           '0-1 day',
           CASE WHEN p.today - l.as_of <= 1 THEN ''
                ELSE 'nights were missed: reporting/refresh/refresh.sh <db> nightly --days ' || (31 + p.today - l.as_of) END
    FROM params p, last_success l
    UNION ALL
    -- What: days between the last successful run and the latest admission it found.
    -- Why:  the refresh can succeed while the clinical system has stopped sending visits; then every report
    --       silently stops at that day.
    SELECT 'M-04', 'New visits are still arriving',
           CASE WHEN l.as_of - l.data_through <= 1 THEN 'GREEN' WHEN l.as_of - l.data_through <= 7 THEN 'AMBER' ELSE 'RED' END,
           'latest visit ' || l.data_through || ', ' || (l.as_of - l.data_through) || ' day(s) before the run',
           '0-1 day',
           CASE WHEN l.as_of - l.data_through <= 1 THEN ''
                ELSE 'ask the clinical system''s owners whether the extract or feed has stopped' END
    FROM last_success l
    UNION ALL
    -- What: the last successful run's duration against the median of up to 7 earlier runs of its type.
    -- Why:  a refresh creeping towards the morning is a warning before it becomes a missed night.
    SELECT 'M-05', 'Refresh time normal',
           CASE WHEN h.runs < 3 THEN 'GREEN'
                WHEN extract(epoch FROM l.finished_at - l.started_at) > 3.0 * h.median_s THEN 'RED'
                WHEN extract(epoch FROM l.finished_at - l.started_at) > 1.5 * h.median_s THEN 'AMBER'
                ELSE 'GREEN' END,
           l.run_type || ' took ' || round(extract(epoch FROM l.finished_at - l.started_at)::numeric, 1) || ' s',
           CASE WHEN h.runs < 3 THEN 'not enough history yet (' || h.runs || ' earlier run(s))'
                ELSE 'median ' || round(h.median_s::numeric, 1) || ' s of the last ' || h.runs END,
           CASE WHEN h.runs >= 3 AND extract(epoch FROM l.finished_at - l.started_at) > 1.5 * h.median_s
                THEN 'compare with reporting/refresh/SCHEDULE.md timings; check server load and data volume' ELSE '' END
    FROM last_success l, duration_history h
    UNION ALL
    -- What: the reconciliation checks (kind 'self': clinical = reporting + quality log; summaries = detail)
    --       that don't match.
    -- Why:  if they disagree, a report could be fast and wrong; they are judged on any data, at any scale.
    SELECT 'M-06', 'Reports match the detail',
           CASE WHEN count(*) FILTER (WHERE v.actual IS DISTINCT FROM v.expected_value) = 0 THEN 'GREEN' ELSE 'RED' END,
           (count(*) - count(*) FILTER (WHERE v.actual IS DISTINCT FROM v.expected_value)) || ' of ' || count(*)
               || ' reconciliation checks pass'
               || coalesce(' (failing: ' || string_agg(v.check_id, ', ') FILTER (WHERE v.actual IS DISTINCT FROM v.expected_value) || ')', ''),
           'all pass',
           CASE WHEN count(*) FILTER (WHERE v.actual IS DISTINCT FROM v.expected_value) = 0 THEN ''
                ELSE 'do not use today''s numbers; run the weekly full reload, then reporting/checks/verify_all.sql' END
    FROM verify_results v
    WHERE v.kind = 'self'
    UNION ALL
    -- What: visits in the last 7 days of data against the usual week.
    -- Why:  weekly volume is steady in this data (1,279-1,383 a week at 1x), so a drop means missing data.
    SELECT 'M-07', 'Visit volume normal',
           CASE WHEN v.usual_week = 0 THEN 'RED'                     -- no visits at all for 13 weeks
                WHEN v.last_week >= 0.75 * v.usual_week THEN 'GREEN'
                WHEN v.last_week >= 0.50 * v.usual_week THEN 'AMBER' ELSE 'RED' END,
           v.last_week || ' visits admitted in the 7 days before the run',
           'about ' || round(v.usual_week) || ' a week (12 weeks before that)',
           CASE WHEN v.usual_week > 0 AND v.last_week >= 0.75 * v.usual_week THEN ''
                WHEN v.usual_week = 0 THEN 'no visits at all in the 13 weeks before the run: the feed or extract has stopped'
                ELSE 'part of the clinical system may have stopped sending visits; check with its owners' END
    FROM volume v
    UNION ALL
    -- What: each data problem's rate in the last 31 days against the 91 days before (AMBER above 1.5 times,
    --       RED above 2 times the usual rate; fewer than 20 cases is too few to judge).
    -- Why:  a sudden jump usually means a source system started sending bad records, which would distort
    --       the reports quietly (the cleaning rules keep them out of the totals, but they still need fixing).
    SELECT d.check_id, d.check_name,
           CASE WHEN d.recent_n < 20 OR d.recent_pct <= 1.5 * d.usual_pct THEN 'GREEN'
                WHEN d.recent_pct > 2.0 * d.usual_pct THEN 'RED' ELSE 'AMBER' END,
           d.recent_n || ' in the last 31 days (' || round(d.recent_pct, 2) || '%)',
           round(d.usual_pct, 2) || '% in the 91 days before',
           CASE WHEN d.recent_n < 20 OR d.recent_pct <= 1.5 * d.usual_pct THEN ''
                ELSE 'find the source of the new records (reporting.quality_log, fact flags) and tell its owners' END
    FROM drift d
)
-- What: the checks, then the OVERALL row (the worst status of all).
-- Why:  the person reading needs one word first, then the reason.
SELECT check_id, status, check_name, found, usual, action
FROM (
SELECT check_id, status, check_name, found, usual, action
FROM checks
UNION ALL
-- What: the OVERALL row; RED when no refresh has ever succeeded.
-- Why:  without a successful run, M-01, M-03, M-04, M-05 and M-07 return no row at all, so "worst of the rows"
--       alone could wrongly say GREEN.
SELECT 'OVERALL',
       CASE WHEN NOT EXISTS (SELECT 1 FROM last_success) OR bool_or(status = 'RED') THEN 'RED'
            WHEN bool_or(status = 'AMBER') THEN 'AMBER' ELSE 'GREEN' END,
       'Can today''s numbers be trusted?',
       coalesce('data as of ' || (SELECT data_through FROM last_success)
                || ', refreshed ' || (SELECT to_char(finished_at, 'YYYY-MM-DD HH24:MI') FROM last_success),
                'no successful refresh found'),
       '',
       CASE WHEN NOT EXISTS (SELECT 1 FROM last_success)
                 THEN 'NO: no refresh has succeeded yet; run reporting/refresh/refresh.sh'
            WHEN bool_or(status = 'RED')   THEN 'NO: read the RED rows before using today''s numbers'
            WHEN bool_or(status = 'AMBER') THEN 'YES, with care: read the AMBER rows'
            ELSE 'YES' END
FROM checks
) AS monitor
ORDER BY check_id = 'OVERALL', check_id;
