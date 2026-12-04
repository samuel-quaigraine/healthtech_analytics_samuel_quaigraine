# ADR 0001: Fact table grain

- Status: accepted
- Date: 2026-12-03
- Answers: SPA-10, PHX-13, BIL-10, BIL-01, BIL-03, BIL-04, BIL-11, REL-03, REL-05, REL-06, ENC-11, REL-13, PAT-01,
  RDM-16, ENC-01, ENC-02
- Related: ADR 0002 (diagnoses and procedures), ADR 0004 (provider history), ADR 0006 (readmissions)

## Context

The reporting layer is a star schema: one central table of facts (things that happened, with their amounts)
surrounded by small lookup tables called dimensions (who, where, when, what kind). The first decision is what one
row of the central table stands for, its **grain**. Everything else follows from it: what can be counted, what can
be added up safely, and what can't be answered at all.

All four questions are about visits:

- Q1 counts visits and distinct patients by specialty, visit type and month.
- Q2 looks at the diagnoses and procedures recorded on each visit.
- Q3 compares each discharge with the same patient's next visit.
- Q4 adds up the money billed for each visit, by specialty and month.

Four facts from the diagnosis shape the decision:

1. **Which specialty a visit belongs to is not obvious.** The visit's own `specialty_id` is the provider's
   *current* specialty written onto past visits (PHX-13: 4,737 pre-move visits of the 15 movers who changed
   specialty carry the new one), plus about 1% noise (SPA-01: 1,397 visits). The recommended rule (SPA-10)
   changes the specialty of 6,088 visits (4.4%); Neurology gains 918 visits (+10%).
2. **Payment status can't be trusted; the amounts can.** The status contradicts the money on 81,685 bills, 60%
   (BIL-10), and every status has the same mix of nothing / part / full payment (FLD-49). Bills are always dated on
   the visit's admission day (BIL-11: 0 exceptions), so "revenue by month" and "visits by month" use the same date.
   About one bill per visit, but some visits carry two (`findings/relationships/exports/children_per_visit.csv`).
3. **Not every visit row is a real, distinct visit.** 2,806 visits are empty: no diagnosis, procedure or bill
   (REL-03). 261 of them are duplicate copies of a real visit (REL-05, ENC-11); the one remaining "duplicate" pair
   is two real visits (REL-13). The other 2,545 are unexplained: cancellations, no-shows or failed loads (REL-06).
4. **Not every patient ID is a distinct person.** 424 patients are stored twice under a new ID, and both copies
   have visits of their own (PAT-01); this hides 250 readmissions (RDM-16) and over-counts distinct patients.

## Decision

### The grain, in one sentence

**One row of `reporting.fact_encounter` is one clinical encounter: one patient's visit to one provider, as recorded
in `clinical.encounters`, after the 261 empty duplicate copies are removed.**

### What each row carries

| Part | What | Rule / evidence |
| --- | --- | --- |
| Keys to dimensions | admission date, patient, provider (the Type 2 row valid on the admission date), department, **specialty at the time**, visit type | provider row chosen by date, never "current" (ADR 0004) |
| Specialty | `specialty_key` by the SPA-10 rule: (1) from 2025-07-01, the specialty of the department where the visit took place; (2) before that, the provider's specialty at the time from the Type 2 provider dimension; (3) for the 240 visits by unknown providers, the visit's own specialty (SPA-09) | SPA-10, PHX-13, cleaning rule R-17 |
| Specialty lineage | `specialty_source` (department / provider history / visit fallback) and the raw `visit_specialty_id`, with a flag where they differ | so the 6,088 changed visits (SPA-10) can be traced and explained |
| Visit facts | admission date, discharge date, length of stay, visit type, raw discharge disposition, admission source | as recorded; reversed dates (ENC-10, 180) become unknown (R-13) |
| Quality flags | `is_empty_visit`, `is_open`, `after_recorded_death`, `overlaps_previous`, `dates_reversed`, `unknown_provider`, `unknown_patient` | cleaning rules R-09, R-13..R-16, R-10, R-11 |
| Revenue measures | `charged_amount` = sum of the visit's bills' `charge_amount`; `collected_amount` = sum of their `paid_amount`; `bill_count` | see below |

### Revenue: charged and collected, never payment status

- **Charged** is what was billed; **collected** is what was actually received (`paid_amount`). Q4 reports both,
  side by side, per specialty and month. At 4× the baseline answer is 1,058.6 million charged and 734.5 million
  collected, 69.4% (`baseline/README.md`); the gap is itself information for Dr. Mensah.
- `payment_status` is **not** a measure and not used to filter. It stays in the staging data with a
  `status_conflict` flag (R-28), because it contradicts the amounts on 60% of bills (BIL-10).
- Before summing: the 420 duplicate bills are dropped (BIL-01, R-24) and the sign of the 141 negative charges is
  corrected, keeping the raw value (BIL-04, R-26). Bills paid more than charged (436) are kept and flagged (BIL-05,
  R-27).
- Bills are added up **per visit** on the way in, so the fact has one row per visit even when a visit has two
  bills. Revenue month = admission month (BIL-11).
- The 311 bills for visits that don't exist (BIL-03, 636,177.56 charged, nothing paid) can't sit on a visit row.
  They go to a rejects table with the reason, and Q4 shows them as one reconciliation line ("billed to unknown
  visits"), so the totals still reconcile with `clinical.billing`.

### What counts as one encounter

| Case | Rows (1×) | Decision | Evidence |
| --- | --- | --- | --- |
| Empty duplicate copies | 261 | **left out** of the fact, logged in a rejects table | REL-05, ENC-11, R-08 |
| The one non-empty "duplicate" pair | 1 pair | **kept as two visits** | REL-13 |
| Other empty visits | 2,545 | **kept**, with `is_empty_visit = true`. Q1 shows them as a separate column ("of which no diagnosis, procedure or bill"), so the reader sees the workload with and without them; Q3 never counts an empty visit as a readmission (ADR 0006); Q4 has no money on them anyway | REL-03, REL-06, R-09 |
| Open visits (no discharge) | 565 | kept, `is_open = true`; counted in Q1 (the patient was admitted) | ENC-07, R-14 |
| Visits after a recorded death | 9,400 | kept, flagged; counted in Q1, because the death record is the likelier error | ENC-12, ENC-21, R-15 |
| Unknown patient or provider | 95 / 240 | kept, pointing at an "Unknown patient" / "Unknown provider" row | ENC-01, ENC-02, R-10, R-11 |

### What counts as one patient

- The 424 duplicate patient copies are **merged into the original**: the patient dimension has one row per person,
  and the copies' 1,584 visits point at the original patient (PAT-01, R-04). This is what makes Q1's distinct
  patients correct and recovers the 250 hidden readmissions (RDM-16).
- The raw `source_patient_id` stays on every fact row, and every merge is logged, so any merge can be traced back or
  undone.
- The 77 patients (in 39 groups) who share name and birth date but differ elsewhere are **not** merged; they are flagged as possible
  duplicates (PAT-02, R-05). Merging on weak evidence would join two real people's records.

## Alternatives considered

| Alternative | Why rejected | Evidence |
| --- | --- | --- |
| **One row per bill** | Answers Q4 only. Visits with no bill (the empty ones) vanish from Q1, and visits with two bills are counted twice | REL-03; `children_per_visit.csv` |
| **One row per diagnosis × procedure** | Multiplies every visit by its number of pairs, so visit counts and money are inflated unless every query de-duplicates. At 4× the baseline Q2 join turns 554,752 visits into 948,072 pair rows | `benchmarks/results.md` (Q2 plan) |
| **One row per specialty per month** (a summary as the central table) | Can't be broken down further, can't count distinct patients across months, and can't answer Q3, which needs each patient's sequence of visits. Summaries can be built *from* the encounter grain (ADR 0003), never the other way round | Kimball & Ross, *The Data Warehouse Toolkit*, ch. 2 (declare the finest grain) |
| **One row per episode of care** (transfers stitched into one stay) | Transfers can't be linked: arriving as a transfer is unrelated to the previous visit ending "transferred" (V = 0.0003) | FLD-27, FLD-26 |
| **Specialty from the visit's own `specialty_id`** | It is today's specialty written onto past visits: 4,737 pre-move visits mislabelled; fails the "where they were at the time" requirement | PHX-13, SPA-06 |
| **Specialty from the provider's current specialty** | Same problem: current only, 99% agreement with the visit specialty precisely because both hold today's value | SPA-01, PHX-13 |
| **Specialty from the visit's department only** | Missing on every visit before 2025-07-01: 57,434 visits (41.4%) would have no specialty | ENC-03, PHX-02 |
| **Revenue from `payment_status`** | Contradicts the amounts on 60% of bills and carries no information about them | BIL-10, FLD-49 |
| **Deleting the 2,545 empty visits** | Nobody can say whether they are no-shows, cancellations or failed loads; deleting would hide a 2% question the source owners should answer | REL-06; findings memo §6 |

## Consequences

- One fact row per encounter: at 1× that is 138,688 − 261 = 138,427 rows; 4× and 12× follow the same rule.
- **Numbers will differ from the baseline answers, by design.** Specialty totals move by up to 10% (SPA-10,
  Neurology +918 visits at 1×); duplicate patients and copies are no longer double-counted. The re-timed answers
  include a short reconciliation against `baseline/results/` so nobody mistakes a correction for a bug:
  `reporting/README.md`, "How the answers differ from the as-is baseline".
- Every rule that changes a number leaves a trace: a flag on the row, a rejects table, or a log of merges. Nothing is
  silently deleted, which is the transparency Dr. Mensah asked for after the cancelled contract.
- Q2 needs separate bridge tables to reach diagnoses and procedures without breaking this grain (ADR 0002).
- Specialty before July 2025 depends on the provider history and its confidence (ADR 0004); the fact inherits that
  uncertainty, and `specialty_source` shows which rule each visit used.

## What this cannot do

- **Which diagnosis or procedure drove the cost.** Bills are per visit, not per diagnosis or procedure; the bridges
  (ADR 0002) say what was on the visit, not what each item cost.
- **Per-bill questions** (which payer paid which part, when a bill was settled): the fact sums a visit's bills. The
  cleaned bill rows stay in staging if such a question comes up.
- **Episodes of care** across transfers (FLD-27): each transfer is a separate encounter.
- **Prove that the 2,545 empty visits are real**, or that the 424 merges are right beyond the six matching fields:
  both are flagged, logged and listed as questions for the source owners (findings memo §6).
- **Reliable age, sex or region breakdowns**: sex and region carry no signal (FLD-01..04), 1,715 birth dates are
  impossible (R-06; PAT-07..09, "any of the three" row), and "Paediatrics" visits are no more often children than any other (FLD-07). These
  columns are kept for lineage only.
