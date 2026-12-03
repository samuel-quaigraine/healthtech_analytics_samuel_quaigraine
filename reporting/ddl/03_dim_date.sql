-- =====================================================================================
-- File:    reporting/ddl/03_dim_date.sql
-- Purpose: Creates dim_date, the calendar: one row per day.
-- Access:  WRITES to the reporting schema only (creates an empty table).
-- Run:     part of the full build: DB=healthtech_1x ./scripts/psql.sh reporting/build_all.sql
-- Design:  ADR 0001; erd/reporting_erd.md.
-- =====================================================================================

-- What: one row per calendar day, with its year, quarter, month and weekday already worked out.
-- Why:  Q1 and Q4 group by month; reading "2026-03" from a table is simpler than date arithmetic in
--       every query, and every report uses the same month labels.
CREATE TABLE reporting.dim_date (
    date_key     integer  PRIMARY KEY,       -- yyyymmdd, e.g. 20260315
    full_date    date     NOT NULL UNIQUE,
    year         smallint NOT NULL,
    quarter      smallint NOT NULL CHECK (quarter BETWEEN 1 AND 4),
    month        smallint NOT NULL CHECK (month BETWEEN 1 AND 12),
    month_name   text     NOT NULL,
    year_month   text     NOT NULL,          -- '2026-03'
    day_of_week  smallint NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),  -- ISO: 1 = Monday
    is_weekend   boolean  NOT NULL
);
