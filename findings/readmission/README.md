# Readmission: the holes in the definition

The brief defines a readmission as **"a discharge followed by a new encounter for the same patient within 30
days"** and asks whether that definition has holes. It has many. Each hole below is a way the literal definition
counts something that isn't a readmission, misses one that is, or can't be judged at all. Every count comes from
`readmission_checks.sql` (RDM-xx).

## The naive rates

Counting every closed visit as a possible starting point ("index visit") and the patient's next visit as the
return:

| Index visits | Index visits counted | Readmitted within 30 days | Rate |
| --- | --- | --- | --- |
| all closed visits | 138,123 | 33,463 | **24.2%** (RDM-01) |
| inpatient stays only | 29,020 | 8,719 | **30.0%** (RDM-02) |

## The holes, in plain English

1. **The wording itself is ambiguous (RDM-03, 1,363 visits).** Does a return on the discharge day count? Must it be
   the *next* visit, or any visit? Three honest readings give 24.1%, 24.2% and 25.0% (inpatient 30.0–31.4%).
   1,363 visits are readmissions under one reading and not under another.
2. **Planned returns (RDM-04, 1,645 readmissions).** A patient sent home with a booked return (for example the next
   chemotherapy cycle) is counted as a readmission. 782 of these are in Oncology, against 48–123 in every other
   specialty.
3. **Deaths (RDM-05, 747).** Visits that ended with the patient's death (`expired`) are still followed by a
   "readmission". A dead patient can't come back, so either the death or the later visit is wrong.
4. **Visits after a recorded death (RDM-06, 4,508).** The return visit happens after the patient's recorded death.
   These are counted as readmissions although they can't be real. With 153 patients "dying" more than once (ENC-21),
   the death record itself is the more likely error.
5. **Transfers (RDM-07, 180).** A patient transferred out and arriving at the next unit the same or next day is one
   continuous stay, not a readmission. Only 180 transfers are followed that quickly; the transfer field can't be
   used to stitch stays together (FLD-27).
6. **Outpatient visits start the clock (RDM-08, 18,376).** Under the literal wording a same-day clinic visit counts
   as a "discharge". More than half of all naive readmissions start from an outpatient visit.
7. **Follow-up appointments count as readmissions (RDM-09, 19,739).** The return visit is an outpatient
   appointment, often the planned check-up after a stay.
8. **Same-day returns (RDM-10, 1,451).** The return is on the discharge day: often the same episode, a transfer,
   or a copy.
9. **Overlapping stays fall out silently (RDM-11, 1,439).** The next visit starts *before* the discharge. The gap is
   negative, so the literal definition ignores it; whether it is a readmission or a data error is unknown.
10. **Duplicate visits (RDM-12, 173).** A copied visit looks like a same-day readmission.
11. **Which specialty is blamed (RDM-13, 28,201 = 84% of readmissions).** Most returns are to a different specialty
    than the discharge. Blaming the discharging or the readmitting specialty barely changes each specialty's rate
    (within 1 point), because the flows balance out; but the choice must be stated.
12. **Open stays can't start the clock (RDM-14, 565).** No discharge date, no 30-day window. 253 are patients still
    admitted in August 2026; 312 were never closed.
13. **The edge of the data (RDM-15, 5,611).** Visits discharged in the last 30 days of the extract, from 2026-08-02
    to 2026-08-31 inclusive, can't be judged. The data ends on 2026-08-31, so their window runs past it and "not
    readmitted" is unknown. Counting them lowers the rate.
14. **Duplicate patients hide readmissions (RDM-16, 250).** When one person has two IDs (PAT-01), a return filed under
    the copy is invisible. Merging the copies reveals 250 more readmissions.
15. **Wrong discharge dates (RDM-17, 180).** Visits discharged before they were admitted start the clock on a wrong
    date.
16. **Empty return visits (RDM-18, 2,696).** The return has no diagnosis, procedure or bill (REL-03); it may not be a
    real visit.

## How far the naive rate is from a defensible one

Closing the holes one after another (inpatient index stays):

| Step | Rule | Index visits | Readmitted | Rate |
| --- | --- | --- | --- | --- |
| 0 | naive: all closed visits | 138,123 | 33,463 | 24.23% |
| 1 | + inpatient index stays only | 29,020 | 8,719 | 30.04% |
| 2 | + drop discharges in the last 30 days | 27,875 | 8,546 | 30.66% |
| 3 | + drop empty and duplicate index visits | 27,620 | 8,471 | 30.67% |
| 4 | + drop reversed-date index visits | 27,583 | 8,460 | 30.67% |
| 5 | + drop deaths and visits after death | 25,305 | 7,526 | 29.74% |
| 6 | + drop planned readmissions | 23,694 | 6,645 | 28.05% |
| 7 | + drop transfers with next visit within 1 day | 23,632 | 6,612 | 27.98% |
| 8 | + return must be a real visit (not empty, copy or after death) | 23,632 | 4,770 | 20.18% |
| 9 | + merge duplicate patients | 23,632 | 4,810 | **20.35%** |

The biggest single change is step 8: 1,842 of the remaining 6,612 "readmissions" (28%) return to a visit that is
empty, a copy, or after the patient's recorded death. The steps are cumulative, so each row's change depends on the
ones before it. The end point is 20.35% with the death rules applied. Without them it is 21.60% (RDM-19), the
headline ADR 0006 adopts. The definition choices in this table, such as inpatient only and which holes to close,
belong in ADR 0006.

### With and without the death exclusion (RDM-19)

The `expired` outcome is unreliable (ENC-24, ENC-21), so the fully cleaned rate is shown both ways:

| Variant | Index visits | Readmitted | Rate |
| --- | --- | --- | --- |
| all holes closed, including the three death rules (= step 9) | 23,632 | 4,810 | **20.35%** |
| all holes closed except the death rules (expired index, index after death, return after death) | 25,815 | 5,576 | **21.60%** |

Trusting the death record removes 2,183 index visits and 766 readmissions and lowers the rate by 1.25 points.

By specialty of the index visit (the visit's own specialty, as in the tables above):

| Specialty | With death rules | Without death rules |
| --- | --- | --- |
| Orthopaedics | 21.2% | 22.6% |
| General Surgery | 21.1% | 22.6% |
| Pulmonology | 20.7% | 22.1% |
| Emergency Medicine | 21.1% | 22.1% |
| General Medicine | 20.4% | 21.9% |
| Neurology | 20.1% | 21.8% |
| Psychiatry | 20.3% | 21.4% |
| Nephrology | 20.1% | 21.4% |
| Obstetrics and Gynaecology | 20.1% | 21.2% |
| Oncology | 19.9% | 21.1% |
| Paediatrics | 19.9% | 21.0% |
| Cardiology | 19.4% | 20.2% |

Every specialty rises by 0.8 to 1.7 points; the spread stays narrow (19.4–21.2% with, 20.2–22.6% without) and no
specialty stands out either way.

*Caveat on every specialty table in this file:* visits are grouped by the visit's own `specialty_id`, which differs
from the specialty at the time on 6,088 visits, 4.4% (SPA-10). The reporting layer uses the recommended rule
instead (ADR 0006, ADR 0004); its per-specialty rates are in `reporting/results/<scale>/q3_readmissions.csv`.

## By specialty

| Specialty | Naive inpatient rate | Rate after all holes closed |
| --- | --- | --- |
| Orthopaedics | 29.5% | 21.2% |
| General Surgery | 29.4% | 21.1% |
| Emergency Medicine | 29.0% | 21.1% |
| Pulmonology | 30.0% | 20.7% |
| General Medicine | 28.6% | 20.4% |
| Psychiatry | 28.1% | 20.3% |
| Obstetrics and Gynaecology | 27.8% | 20.1% |
| Nephrology | 29.0% | 20.1% |
| Neurology | 28.0% | 20.1% |
| Paediatrics | 27.7% | 19.9% |
| **Oncology** | **39.4%** | **19.9%** |
| Cardiology | 27.4% | 19.4% |

**Oncology looks like the worst readmitter on the naive count (39.4%), mostly because of planned chemotherapy
returns, and is average once every hole is closed (19.9%).** After cleaning, every specialty sits between 19.4% and 21.2%: in this extract no specialty
"keeps readmitting" more than the others. Reporting the naive ranking would send leadership after the wrong
specialty.

## How to regenerate

```bash
./scripts/psql.sh findings/readmission/readmission_checks.sql > findings/output/readmission_checks.txt
```
