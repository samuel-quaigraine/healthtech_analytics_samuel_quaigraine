# ADR 0006: Readmission definition and its holes

- Status: accepted (the official rule needs Dr. Mensah's sign-off on the two open choices at the end)
- Date: 2026-12-03
- Answers: RDM-01..RDM-19, ENC-24, ENC-12, ENC-21, FLD-17, FLD-20, FLD-21, FLD-27, PAT-01, REL-03, ENC-11
- Related: ADR 0001 (one row per visit, merged patients, specialty at the time), ADR 0003 (candidate C3), ADR 0005
  (recomputed for every patient touched by a refresh)

## Context

The brief defines a readmission as **"a discharge followed by a new encounter for the same patient within 30
days"** and asks whether that definition has holes. A penalty based on the readmission rate starts next fiscal
year, so the rule must be exact, explainable and stable.

Read literally, over all closed visits, the rate is **24.23%** (33,463 of 138,123, RDM-01); over inpatient stays
only, **30.04%** (8,719 of 29,020, RDM-02). The readmission topic found 16 holes in the wording
(`findings/readmission/README.md`); closing them one after another brings the inpatient rate to **20.35%**
(waterfall step 9). The largest single step is requiring the return to be a real visit: 1,842 of the remaining
6,612 "readmissions" (28%) return to a visit that is empty, a copy, or after the patient's recorded death.

One value the rule would normally rely on can't be trusted: **the "expired" (death) outcome**.

- Outpatients "die" as often as inpatients: 1.9% vs 2.0% (FLD-20); the outcome barely depends on the type of visit
  (FLD-21, V = 0.0475), and only "planned readmission" behaves plausibly.
- 153 patients "die" two to four times (ENC-21), and 9,400 visits happen after a recorded death, up to 721 days
  later (ENC-12).
- Together these make the death record the likelier error, not the later visits (ENC-24).

So the death rules are tested both ways (RDM-19): with every other hole closed, the inpatient rate is **20.35%**
when deaths are trusted and **21.60%** when they are not.

## Decision

### The rule, in plain words

> A **readmission** is counted when a patient discharged from an **inpatient stay** comes back for **any real
> visit** within **0 to 30 days** of the discharge. Each stay is judged once, against the patient's **next** visit.
> The rate is readmitted stays ÷ stays that could be judged, reported under the **specialty that discharged the
> patient, as it was at the time**.

### How each hole is handled

| Hole | Count (1×) | Decision | Why |
| --- | --- | --- | --- |
| Outpatient visits start the clock | 18,376 readmissions (55%) | **closed**: only inpatient stays are index stays ("index stay" = the stay whose discharge starts the 30-day clock) | a clinic visit isn't a discharge; inpatient stays are the usual base for a penalty (RDM-08, RDM-02) |
| Ambiguous wording | 1,363 stays change status | **pinned**: the patient's **next** visit, 0–30 days after discharge (same day included) | one test per stay; the reading the waterfall is built on (RDM-03) |
| Discharges in the last 30 days of data | 5,611 | **closed**: not judged until 30 days have passed (each night, stays whose window has closed become judgeable) | counting them as "not readmitted" lowers the rate (RDM-15) |
| Empty or duplicate index stays | 255 stays (step 3) | **closed**: not index stays | no evidence the stay happened (REL-03, ENC-11) |
| Discharged before admitted | 180 visits | **closed**: not index stays (discharge date unknown, ADR 0001) | the clock would start on a wrong date (RDM-17, ENC-10) |
| Planned returns (e.g. the next chemotherapy cycle) | 1,645 readmissions, 782 in Oncology | **closed**: a stay discharged as `planned_readmission` is not an index stay. Excluded from the rate, never deleted | the one outcome value that behaves plausibly (FLD-21); it is what makes Oncology look worst (RDM-04) |
| Transfers with the next visit within a day | 180 readmissions | **closed**: one continuous stay, not a readmission | the only case where the transfer outcome and the dates agree; transfers can't be stitched further (RDM-07, FLD-27) |
| Return to an empty visit or a duplicate copy | 2,696 / 173 | **closed**: the return must be a real visit | no diagnosis, procedure or bill on the return (RDM-18, RDM-12) |
| Duplicate patients | 250 hidden readmissions | **closed**: copies are merged into one patient (ADR 0001) | otherwise a return under the copy is invisible (RDM-16, PAT-01) |
| Death at discharge, and visits after a recorded death | 747 / 4,508 readmissions | **reported both ways; the headline does not apply the death rules** (see below) | the death record is unreliable (ENC-24) |
| Return is an outpatient appointment | 19,739 readmissions | **open, counted**: the brief says "a new encounter", any kind; flagged so it can be switched | needs Dr. Mensah's choice (RDM-09) |
| Same-day returns | 1,451 | **counted**, unless a copy or a transfer (handled above) | a same-day return after discharge is a return (RDM-10) |
| Next visit starts before the discharge (overlap) | 1,439 stays | **not counted**, and the count is reported next to the rate | a negative gap is not "after the discharge"; whether it is an error is unknown (RDM-11, R-16) |
| Open stays | 565 | **can't be index stays** (no discharge date), reported | 312 were never closed: a source problem (RDM-14, ENC-08) |
| Which specialty is blamed | 84% of returns go to another specialty | **the discharging specialty**, at the time (ADR 0001, SPA-10 rule) | the penalty measures the discharge; the choice moves each specialty's rate by at most 1 point (RDM-13) |

### Deaths: the headline does not trust "expired"

| Variant | Index stays | Readmitted | Rate |
| --- | --- | --- | --- |
| **Headline: all holes closed, death rules not applied** | 25,815 | 5,576 | **21.60%** |
| All holes closed, death rules applied (expired at discharge, stay after death, return after death) | 23,632 | 4,810 | **20.35%** |

(RDM-19.) The rate with the death rules is always shown beside the headline. Applying them would remove 2,183 stays
and 766 readmissions on the strength of a value that "kills" outpatients as often as inpatients and patients up to
four times. If the source owners confirm that the death records are right and the later visits wrong, the headline
switches to the second row; nothing else changes. The flags `after_recorded_death` and `repeated_death` stay on
every visit (cleaning rule R-15).

### By specialty, both ways (1×)

| Specialty | Naive inpatient (RDM-02 basis) | Without death rules (headline) | With death rules |
| --- | --- | --- | --- |
| Orthopaedics | 29.5% | 22.6% | 21.2% |
| General Surgery | 29.4% | 22.6% | 21.1% |
| Pulmonology | 30.0% | 22.1% | 20.7% |
| Emergency Medicine | 29.0% | 22.1% | 21.1% |
| General Medicine | 28.6% | 21.9% | 20.4% |
| Neurology | 28.0% | 21.8% | 20.1% |
| Psychiatry | 28.1% | 21.4% | 20.3% |
| Nephrology | 29.0% | 21.4% | 20.1% |
| Obstetrics and Gynaecology | 27.8% | 21.2% | 20.1% |
| **Oncology** | **39.4%** | **21.1%** | **19.9%** |
| Paediatrics | 27.7% | 21.0% | 19.9% |
| Cardiology | 27.4% | 20.2% | 19.4% |

(`findings/readmission/README.md`, RDM-19.) These figures use the visit's own specialty, as the diagnosis did; the
reporting layer will use the specialty at the time (ADR 0001), which moves 4.4% of visits (SPA-10), so the reporting
layer's answer differs slightly. The message doesn't: **once the holes are closed, no specialty stands out**, and
Oncology falls from the worst on the naive count to average, because its excess was planned chemotherapy returns.

### How it is built

**As built:** the reporting layer gives **21.65%** without the death rules and **20.39%** with them at 1×
(and exactly the same at 4× and 12×), against 21.60% / 20.35% in RDM-19. The difference (2 stays, 14 readmissions;
9 with the death rules) is fully explained by two causes and reconciled row by row in
`reporting/results/1x/q3_reconciliation.txt`: the reporting fact has no empty duplicate copies, which hid some stays'
real next visit; and the readmission check took some flags from the unmerged patient's next visit, where the reporting
layer uses the merged person's next visit for every test. By specialty, every rate lies between 20.8% and 22.8%
(`reporting/results/1x/q3_readmissions.csv`): the message below is unchanged.

The rule is a short, commented SQL query over the fact table: each inpatient stay next to the same (merged)
patient's next visit, with one yes/no column per hole. Keeping the yes/no columns, rather than only the final
rate, is what lets the same query show the headline, the death variant, and the waterfall. Whether that is
pre-computed is ADR 0003's decision (candidate C3).

## Alternatives considered

| Alternative | Why rejected | Evidence |
| --- | --- | --- |
| **The literal wording**, all visits as index | Clinic visits start the clock: 55% of "readmissions" start from an outpatient visit | RDM-01, RDM-08 |
| **Naive inpatient rate** (30.04%) | Counts planned returns, impossible returns, copies and empty visits; blames Oncology wrongly (39.4%) | RDM-02, RDM-04, waterfall |
| **"Any later visit"** instead of the next visit | One stay could be matched by several returns; the readings differ on 1,363 stays (24.1–25.0%) | RDM-03 |
| **Apply the death rules in the headline** | Rests on an outcome value with no signal; kept as the second figure instead | ENC-24, FLD-20, ENC-21, RDM-19 |
| **Inpatient and emergency stays together** as index stays | The two labels can't be told apart by length of stay (FLD-17); but "inpatient" is the label the penalty will use, so the recorded label is followed and the doubt is stated | FLD-17, ENC-22 |
| **Blame the readmitting specialty** | Moves rates by at most 1 point, and the penalty measures the discharge | RDM-13 |
| **Delete planned readmissions or deaths** | They are real outcomes or unresolved questions: excluded from the rate, kept in the data | RDM-04, R-15 |

## Consequences

- One rule, written in plain words and in one readable query, replaces the "under an hour" manual exercise.
- Every reported rate carries its companion: the death-rule variant, and the counts of overlaps and open stays that
  couldn't be judged.
- The rate for the latest month firms up over the following 30 days (stays become judgeable as their window
  closes); reports label the last month as provisional.
- The headline (about 21–22%) is far below the literal inpatient rate of 30%, and the specialty ranking changes. Both must be
  explained to leadership before the penalty year, or the literal number will be quoted.

## What this cannot do

- **Say who really died.** The death record is unreliable; only the source owners can say whether the "expired"
  outcome or the later visit is wrong.
- **See returns to hospitals outside the network**, or patients who left the network.
- **Tell planned from unplanned returns** beyond the discharge outcome; 782 of the planned returns are in Oncology,
  consistent with chemotherapy cycles, but nothing else in the data confirms "planned".
- **Stitch transfers into one stay** beyond the 0–1 day rule (FLD-27).
- **Match the penalty scheme's own definition** (for example, excluded conditions or a minimum stay), which isn't in
  the brief. Two choices are left for Dr. Mensah: (1) should a return to an outpatient appointment count
  (19,739 at 1×, RDM-09)? (2) should emergency stays be index stays too (FLD-17)? Both are a filter on columns the
  fact already carries.
