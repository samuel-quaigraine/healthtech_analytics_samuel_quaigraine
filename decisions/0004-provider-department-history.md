# ADR 0004: Tracking provider department history (Type 2)

- Status: accepted
- Date: 2026-12-03
- Answers: PHX-01..PHX-13, SPA-06, SPA-10, ENC-03, FLD-15, PRO-07
- Related: ADR 0001 (the fact carries the specialty at the time), ADR 0005 (the nightly change check)

## Context

Compliance requires that **reports about the past reflect where a provider worked at the time**, not where they
work today, and that this is tracked from now on. The clinical system keeps only each provider's **current**
department (`providers.department_id`): when a provider moves, the old value is overwritten and gone.

What the extract can and can't tell us (`findings/provider_history/`):

- **From 2025-07-01 the history is recorded.** A system upgrade added the department to every visit; coverage is
  0% in every month before and 100% in every month after (PHX-01, PHX-02, ENC-03). The visit's department follows
  the provider's department on 95.5% of visits, 100% for providers who never moved (FLD-15).
- **29 providers moved**, each **exactly once** (PHX-03, PHX-07); 289 stayed in their current department throughout
  (PHX-04). One move date per mover explains 98.5% of their recorded visits: only 111 of 7,387 don't fit (PHX-05,
  PHX-06). 15 of the 29 moves also changed specialty (PHX-08).
- **Before 2025-07-01 nothing records a department**, and the specialty can't stand in: a provider's visit specialty
  never changes, even across a move (PHX-09), because it is the provider's **current** specialty written onto past
  visits. For the 15 specialty-changing movers, 4,737 visits before their move carry the new specialty (PHX-13).
- So a move before July 2025 is invisible. If moves happened at the same pace as after (about 2.1 a month), about
  **21 moves** left no trace. That is an **estimate**, not a finding (PHX-11).

## Decision

### 1. A Type 2 provider dimension

`reporting.dim_provider` keeps **one row per provider per period**. When a tracked attribute changes, the current
row is closed and a new row is added, instead of overwriting (that is what "Type 2" means; "Type 1" would overwrite).

| Column | Meaning |
| --- | --- |
| `provider_key` | the row's own ID (a "surrogate key": a number the reporting layer assigns, one per period) |
| `provider_id` | the clinical system's provider ID (the same on every row of one provider) |
| `department_id`, `hospital`, `specialty_id` | **tracked**: where the provider worked in this period, and the specialty they practised there |
| name, NPI | not tracked: corrected in place on every row (a name fix is not history) |
| `valid_from`, `valid_to` | the period this row is true for; the open row ends `9999-12-31`; the first row starts `1900-01-01` ("since the start of the records") |
| `is_current` | true only on the open row |
| `history_basis` | how we know: `recorded`, `inferred` or `assumed` (see 3) |

Guard rails in the DDL: a unique index on `provider_id` where `is_current` (never two current rows), and a load
check that no provider has two rows covering the same date.

The `active` flag is **not** tracked or used: all 12 "inactive" providers saw patients in the last 30 days (PRO-07,
cleaning rule R-22).

### 2. How the fact finds the right row

Each visit is linked to the provider row **valid on its admission date** (`admission_date BETWEEN valid_from AND
valid_to`), never to the current row. Visits by the 240 unknown providers link to one "Unknown provider" row
(PHX-12, R-11).

### 3. The backfill: what goes in on day one

The move dates are **re-derived in SQL from `clinical.encounters`** with the same fitting logic as
`findings/provider_history/provider_history_checks.sql` (not typed in by hand), and the load checks that it finds
the same 29 movers and dates as the table in `findings/provider_history/README.md`.

| Provider group | Rows | Periods | `history_basis` | Confidence |
| --- | --- | --- | --- | --- |
| 289 providers who never moved (PHX-04) | 2 each | `1900-01-01` – `2025-06-30`, current department · `2025-07-01` – open, current department | `assumed` · `recorded` | **low** · **high** |
| 29 movers (PHX-03, PHX-07) | 3 each | `1900-01-01` – `2025-06-30`, old department · `2025-07-01` – day before the fitted move, old department · move date – open, current department | `inferred` · `recorded` · `recorded` | **medium** · **high** · **high** |
| Unknown providers (PHX-12) | 1 | all dates | n/a | none |

That is 289 × 2 + 29 × 3 + 1 = 666 rows on day one. The non-movers' history is split at 2025-07-01 even though their
department doesn't change: the split is what lets every visit carry how much we really know about it.

### 4. The specialty at the time (PHX-13)

- Each row's `specialty_id` is the specialty practised **in that period**: the current specialty on the open row; for
  a mover's old rows, the specialty of the old department (department names are specialty names). This is the
  "provider's specialty at the time" in the SPA-10 rule that ADR 0001 puts on the fact.
- From 2025-07-01 the fact takes the specialty of the department **recorded on the visit**, which wins over the
  dimension. So the 111 visits that don't fit their provider's fitted move date (PHX-06) are reported where they
  were actually recorded.
- The visit's own `specialty_id` is never used for providers we know (it is the overwritten current value, PHX-13).

### 5. From now on: the nightly change check

Every refresh (ADR 0005) compares each provider's current department and specialty in `clinical.providers` with the
open row, in one transaction:

1. **Close** the open row of every provider whose department or specialty changed: `valid_to` = the day before the
   change, `is_current = false`. The comparison uses `IS DISTINCT FROM`, which also catches a change to or from an
   empty value (a plain `<>` would miss it).
2. **Insert** a new open row (`history_basis = recorded`) for every provider who now has no open row: both the
   providers just closed and brand-new providers.

**The change date.** The clinical system doesn't record when a provider moved. The change is dated on the day the
refresh first sees it; with a nightly refresh that is at most one day late. If refreshes were missed, the change is
dated by the provider's first visit recorded in the new department since the last successful run, which is exactly
how the backfill dates the 29 historical moves.

Running the check twice changes nothing the second time: a provider who matches the open row is left alone
(idempotent, ADR 0005).

### 6. The recoverability statement (for the memos)

| Period | Share of visits (1×) | Recoverable? | Confidence | Evidence |
| --- | --- | --- | --- | --- |
| From 2025-07-01, known providers | 58.5% (81,106) | **Yes**: the department is on every visit | **High**: 98.5% of movers' visits fit one move date; non-movers 100% in their current department | PHX-01, PHX-03..07, FLD-15, V-18 |
| Before 2025-07-01, the 29 movers | 3.8% (5,307) | **Partly**: their old department, assuming they moved only once | **Medium** | PHX-07, PHX-10 |
| Before 2025-07-01, everyone else | 37.5% (52,035) | **No**: assumed to be the current department; a move would be invisible | **Low**: about 21 moves may be missing (estimate) | PHX-02, PHX-09, PHX-11 |
| Unknown providers | 0.2% (240) | No | none | PHX-12 |

The four rows add up to all 138,688 visits. PHX-01's 81,254 visits with a recorded department also include
the 148 visits by unknown providers from July 2025, which sit in the last row; the first row counts known
providers only (81,106, check V-18 in `reporting/results/1x/verify_load.txt`).

In plain words: **history is fully recoverable from July 2025, partly for the 29 known movers before that, and lost
for everyone else before July 2025, about 37.5% of visits. From the first refresh on, every change is kept, so
nothing more is lost.** Because `history_basis` travels with every visit, any report about the period before July
2025 can say how much of it rests on an assumption.

## Alternatives considered

| Alternative | Why rejected | Evidence |
| --- | --- | --- |
| **Type 1: overwrite with the current department** (what the clinical system does) | It is the cause of the problem: past visits report today's department and specialty | PHX-13: 4,737 visits mislabelled |
| **Type 0: never change after the first load** | Every move from now on would be missed: fails "tracked from now on" | brief |
| **Type 3: a "previous department" column** | Holds one earlier value with no dates; can't say which period a visit fell in, and a second move would overwrite the first | Kimball & Ross, *The Data Warehouse Toolkit*, ch. 2 (slowly changing dimension types) |
| **Use the visit's own department only, no history** | Works only from 2025-07-01; the 57,434 earlier visits would have no department or specialty, and future visits would depend on the front end filling it | ENC-03, PHX-02 |
| **Mark everything before July 2025 as "not recorded"** instead of assuming the current department | Q1, Q3 and Q4 would lose their specialty for 41.4% of visits. Assuming the current department, labelled `assumed` with low confidence, keeps the reports usable and honest | PHX-02, PHX-11 |
| **Use the visit specialty to detect earlier moves** | It never changes for any provider, even across a known move | PHX-09: 0 |
| **Backfill the ~21 estimated missing moves** | An estimate gives a count, not who or when; inventing rows would be a comfortable guess | PHX-11 |
| **Monthly snapshots of every provider** | 318 rows a month that mostly repeat, and a move is only dated to the month; the Type 2 row gives the exact period | Kimball & Ross, *The Data Warehouse Toolkit*, ch. 2 (slowly changing dimension types) |

## Consequences

- Reports by specialty or department reflect where providers were at the time, from July 2025 with high confidence.
  At 1×, 6,088 visits (4.4%) change specialty compared with the as-is visit specialty; Neurology gains 918 visits
  (SPA-10).
- Every visit carries the confidence of its history, so the 37.5% that rest on an assumption are visible, not hidden.
- The nightly check is two short SQL statements in one transaction, readable without any stored procedure.
- If the source owners ever supply real move dates for the period before July 2025, they replace the `assumed` and
  `inferred` rows without changing any query.

## What this cannot do

- **Recover moves before 2025-07-01** for the 289 providers with no recorded move; about 21 may be missing
  (estimate, PHX-11). Their earlier visits are assumed to be in the current department.
- **Prove a mover moved only once** before July 2025: the 29 movers' earlier history rests on that assumption
  (PHX-07 supports it from July 2025 only).
- **Give the exact day of a move**: historical dates are fitted to the visits (111 strays, PHX-06); future dates are
  the day the refresh sees the change.
- **See two changes between refreshes**: only the latest state is visible each night. A daily refresh makes this
  unlikely, not impossible.
- **Track providers missing from the extract** (IDs 9001–9995, 240 visits, ENC-02).
