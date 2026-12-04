-- =====================================================================================
-- File:    reporting/refresh/mark_failed.sql
-- Purpose: After a failed refresh, marks its refresh_log row (still 'running') as 'failed'.
-- Access:  WRITES reporting.refresh_log only.
-- Run:     called by reporting/refresh/refresh.sh when refresh.sql exits with an error.
-- Design:  ADR 0005: a failure rolls back every change, but it must still be on record.
-- =====================================================================================

\set ON_ERROR_STOP 1

-- What: claims the refresh lock before touching the log.
-- Why:  only mark runs as failed when no run is in progress (a row that is 'running' while the lock is
--       free belongs to a run that died).
SELECT pg_try_advisory_lock(hashtext('healthtech_reporting_refresh')) AS got_lock
\gset
\if :got_lock
\else
    \echo 'Another run holds the lock now; leaving refresh_log unchanged.'
    \quit
\endif

-- What: marks every run still 'running' as 'failed', with the time and a pointer to the output.
-- Why:  "data as of" must never come from a run that didn't finish; the on-duty person sees it here.
UPDATE reporting.refresh_log
SET status      = 'failed',
    finished_at = clock_timestamp(),
    message     = 'failed: rolled back, nothing changed; see the refresh output for the error'
WHERE status = 'running';

-- What: releases the lock.
-- Why:  the rerun can start.
SELECT pg_advisory_unlock(hashtext('healthtech_reporting_refresh'));
