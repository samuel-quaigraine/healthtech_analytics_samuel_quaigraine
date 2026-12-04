# Findings: readmission

All hit Q3. "Naive readmission" = a closed visit whose next visit starts 0–30 days after discharge (RDM-01).

| ID | Finding | Rows | How detected (check ID) | Impact on Q3 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| RDM-01 | Naive rate over all closed visits: 33,463 of 138,123 = 24.2% | 33,463 | RDM-01 | the literal answer, before any hole is closed | real edge case (baseline) | high |
| RDM-02 | Naive rate over inpatient index stays: 8,719 of 29,020 = 30.0% | 8,719 | RDM-02 | the usual penalty-scheme base; the brief doesn't say which | real edge case (baseline) | high |
| RDM-03 | The wording is ambiguous: three readings give 24.1% / 24.2% / 25.0% (inpatient 30.0–31.4%); 1,363 index visits are readmitted under the widest reading (any later visit 0–30 days) but not the narrowest (1–30 days) | 1,363 | RDM-03 + detail | the definition must be pinned down (same-day returns? next visit or any visit?) | unclear | medium |
| RDM-04 | 1,645 readmissions follow a planned_readmission discharge; 782 of them in Oncology | 1,645 | RDM-04 + by specialty | inflates the rate, concentrated in Oncology | real edge case (exclude, don't delete) | high |
| RDM-05 | 747 readmissions follow a discharge marked `expired` (death) | 747 | RDM-05 | impossible returns counted as readmissions | bug | high |
| RDM-06 | 4,508 readmissions return after the patient's recorded death | 4,508 | RDM-06 | impossible returns; the death record is the likelier error (ENC-21) | bug | high |
| RDM-07 | Only 180 readmissions follow a transfer with the next visit within a day | 180 | RDM-07 | small; transfers can't be stitched further (FLD-27) | real edge case | low |
| RDM-08 | 18,376 readmissions start from an outpatient visit (55% of naive readmissions) | 18,376 | RDM-08 | the literal wording lets clinic visits start the clock | unclear (definition choice) | high |
| RDM-09 | 19,739 readmissions return to an outpatient visit | 19,739 | RDM-09 | follow-up appointments counted as readmissions | unclear (definition choice) | medium |
| RDM-10 | 1,451 readmissions return on the discharge day | 1,451 | RDM-10 | often one episode, a transfer or a copy | unclear | medium |
| RDM-11 | 1,439 next visits start before the index discharge and silently drop out | 1,439 | RDM-11 | possible readmissions or errors, ignored either way | unclear | medium |
| RDM-12 | 173 readmissions return to a duplicate visit copy | 173 | RDM-12 | false same-day readmissions | bug | medium |
| RDM-13 | 28,201 readmissions (84%) return to a different specialty; blaming discharging vs readmitting specialty changes each specialty's rate by at most 1 point | 28,201 | RDM-13 + detail | the attribution rule must be stated, but barely changes the ranking | real edge case | low |
| RDM-14 | 565 open visits can't start the clock (253 still admitted in Aug 2026, 312 never closed) | 565 | RDM-14 | lost index visits | real edge case / bug | medium |
| RDM-15 | 5,611 index visits are discharged in the last 30 days of data and can't be judged yet | 5,611 | RDM-15 | counting them as "not readmitted" lowers the rate; exclude until their window has passed | real edge case | medium |
| RDM-16 | 250 readmissions are hidden by duplicate patients and appear only once copies are merged | 250 | RDM-16 | undercount | bug | medium |
| RDM-17 | 180 index visits are discharged before admission | 180 | RDM-17 | the clock starts on a wrong date | bug | low |
| RDM-18 | 2,696 readmissions return to an empty visit (no diagnosis, procedure or bill) | 2,696 | RDM-18 | possibly not real visits | unclear | high |
| RDM-19 | Death sensitivity: with every other hole closed, the inpatient rate is 20.35% with the three death-based rules (4,810 of 23,632) and 21.60% without them (5,576 of 25,815); trusting `expired` moves the answer by 1.25 points; by specialty 19.4–21.2% with, 20.2–22.6% without (every specialty +0.8 to +1.7 points) | 2,183 index visits, 766 readmissions | death sensitivity query (after the waterfall) | the answer depends on an unreliable value (ENC-24), so Q3 reports both | real edge case (decision) | medium |

## The two results to take to Dr. Mensah

1. **Closing the holes moves the inpatient rate from 30.0% to 21.60%**, the headline ADR 0006 adopts. If recorded
   deaths are trusted, it is 20.35% (RDM-19; waterfall in README). The largest step is requiring the return to be a
   real visit: not empty, not a copy and not after a recorded death.
2. **The naive ranking points at the wrong specialty.** Oncology has the highest naive inpatient rate (39.4%)
   because of planned chemotherapy returns; after cleaning it is average (19.9%), and all specialties sit between
   19.4% and 21.2%.

The exact rule set (inpatient index only, which exclusions, which specialty is blamed, how to treat the unreliable
`expired` value) is a decision for ADR 0006.
