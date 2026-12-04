-- =====================================================================================
-- File:    reporting/checks/02_provider_history.sql
-- Purpose: Verification of the Type 2 provider dimension and its backfill: V-12 to V-21.
-- Access:  Read-only; writes only to temporary tables.
-- Run:     through reporting/checks/verify_all.sql (needs 00_setup.sql).
-- Design:  ADR 0004; findings/provider_history (PHX-01..12).
-- =====================================================================================

-- What: the 29 movers and move dates published in findings/provider_history/README.md.
-- Why:  ADR 0004: the backfill re-derives them from the visits; this checks it finds the same ones.
CREATE TEMP TABLE expected_moves (provider_id integer, move_date date);

-- What: fills the expected moves, copied from the findings table.
-- Why:  the published evidence the backfill must reproduce (providers are not copied by scale_up.py,
--       so the same 29 apply at every scale).
INSERT INTO expected_moves VALUES
    (3203, '2025-07-15'), (3002, '2025-07-25'), (3225, '2025-07-26'), (3302, '2025-08-06'), (3051, '2025-09-16'),
    (3046, '2025-09-23'), (3198, '2025-11-28'), (3093, '2025-12-17'), (3163, '2025-12-21'), (3310, '2026-01-02'),
    (3007, '2026-01-04'), (3259, '2026-01-28'), (3219, '2026-02-03'), (3180, '2026-02-10'), (3299, '2026-02-15'),
    (3040, '2026-02-28'), (3018, '2026-03-21'), (3284, '2026-04-02'), (3160, '2026-04-16'), (3155, '2026-04-26'),
    (3183, '2026-05-08'), (3089, '2026-05-09'), (3164, '2026-05-24'), (3001, '2026-05-25'), (3110, '2026-05-30'),
    (3147, '2026-06-01'), (3171, '2026-06-02'), (3122, '2026-06-04'), (3195, '2026-06-30');

-- What: adds the provider-history checks: row counts, movers, move dates, no overlapping periods, every
--       visit on a valid row, and visits per history_basis (fact + excluded copies).
-- Why:  proves "where the provider was at the time" is built as ADR 0004 describes, and reproduces the
--       recoverable-vs-lost table (recorded = PHX-01's 81,254 less the 148 unknown-provider visits from
--       July 2025, = FLD-15's 81,106).
INSERT INTO verify_results (check_id, check_description, expected_value, actual, detail, source, kind)
WITH
-- What: visits per history_basis, fact + excluded copies, through the provider row valid on the date.
-- Why:  V-18 to V-21.
basis AS (
    SELECT dp.history_basis,
           count(*) + (SELECT count(*) FROM excluded_copies c WHERE c.history_basis = dp.history_basis) AS visits
    FROM reporting.fact_encounter fe
    JOIN reporting.dim_provider dp ON dp.provider_key = fe.provider_key
    GROUP BY dp.history_basis
)
-- What: rows, movers (an inferred row) and non-movers (an assumed row).
-- Why:  289 x 2 + 29 x 3 + 1 unknown = 666 (ADR 0004).
SELECT 'V-12', 'dim_provider rows', 666, (SELECT count(*) FROM reporting.dim_provider), '', 'ADR 0004', 'fixed'
UNION ALL
-- What: counts inferred history rows: one per mover the backfill found.
-- Why:  must equal the movers of the provider history findings (PHX-03).
SELECT 'V-13', 'Movers found by the backfill', 29,
       (SELECT count(*) FROM reporting.dim_provider WHERE history_basis = 'inferred'), '', 'PHX-03', 'fixed'
UNION ALL
-- What: counts assumed history rows: one per provider who never moved.
-- Why:  the non-movers of PHX-04, so movers plus non-movers cover every provider.
SELECT 'V-14', 'Providers who never moved', 289,
       (SELECT count(*) FROM reporting.dim_provider WHERE history_basis = 'assumed'), '', 'PHX-04', 'fixed'
UNION ALL
-- What: movers whose open row starts on the published move date.
-- Why:  the backfill reproduces the published moves exactly.
SELECT 'V-15', 'Move dates matching findings/provider_history/README.md', 29,
       (SELECT count(*) FROM expected_moves em
          JOIN reporting.dim_provider dp ON dp.provider_id = em.provider_id AND dp.is_current
                                        AND dp.valid_from = em.move_date), '', 'PHX-03, PHX-06', 'fixed'
UNION ALL
-- What: pairs of rows of one provider whose periods overlap.
-- Why:  a visit date must match exactly one row per provider.
SELECT 'V-16', 'Overlapping periods within one provider', 0,
       (SELECT count(*) FROM reporting.dim_provider a
          JOIN reporting.dim_provider b ON b.provider_id = a.provider_id AND b.provider_key > a.provider_key
                                       AND a.valid_from <= b.valid_to AND b.valid_from <= a.valid_to),
       '', 'ADR 0004', 'self'
UNION ALL
-- What: visits whose admission date is outside their provider row's period.
-- Why:  the fact must use the row valid at the time, never the current one.
SELECT 'V-17', 'Visits linked to a provider row not valid on their date', 0,
       (SELECT count(*) FROM reporting.fact_encounter fe
          JOIN reporting.dim_provider dp ON dp.provider_key = fe.provider_key
         WHERE fe.admission_date NOT BETWEEN dp.valid_from AND dp.valid_to), '', 'ADR 0004', 'self'
UNION ALL
-- What: visits per history_basis.
-- Why:  the recoverable-vs-lost table, row by row.
SELECT 'V-18', 'R  Visits with RECORDED history (from 2025-07-01)', 81106,
       (SELECT visits FROM basis WHERE history_basis = 'recorded'), '', 'PHX-01, FLD-15', 'scaled'
UNION ALL
-- What: counts visits linked to an inferred history row (movers, before the upgrade).
-- Why:  the medium-confidence share of the recoverability table (PHX-10).
SELECT 'V-19', 'R  Visits with INFERRED history (movers, before)', 5307,
       (SELECT visits FROM basis WHERE history_basis = 'inferred'), '', 'PHX-10', 'scaled'
UNION ALL
-- What: counts visits linked to an assumed history row (non-movers, before the upgrade).
-- Why:  the low-confidence share of the recoverability table (PHX-11).
SELECT 'V-20', 'R  Visits with ASSUMED history (others, before)', 52035,
       (SELECT visits FROM basis WHERE history_basis = 'assumed'), '', 'PHX-11', 'scaled'
UNION ALL
-- What: counts visits with no provider history (unknown provider).
-- Why:  the unknown-provider visits (ENC-02, PHX-12), so the four bases add up to every visit.
SELECT 'V-21', 'R  Visits with no history (unknown provider)', 240,
       (SELECT visits FROM basis WHERE history_basis = 'unknown'), '', 'PHX-12', 'scaled';
