# Findings: scaled data

| ID | Finding | Rows | How detected (check ID) | Impact | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| SCL-01 | Patients in the second-import block, per copy: 520 / 2,080 / 6,240 at 1× / 4× / 12×: the planted duplicates scale with their copy | 6,240 at 12× | SCL-01 | PAT-14 replaced by a per-copy version at scale | clean | low |
| SCL-02 | Visits in the 1135001+ block, per copy: 3,688 / 14,752 / 44,256 | 44,256 at 12× | SCL-02 | ENC-20 replaced | clean | low |
| SCL-03 | Empty visits outside the block, per copy: 0 at every scale | 0 | SCL-03 | REL-04 replaced | clean | low |
| SCL-04 | Documented visits inside the block, per copy: 882 / 3,528 / 10,584 | 10,584 at 12× | SCL-04 | REL-12 replaced | clean | low |
| SCL-05 | Gaps in the encounter IDs, per copy: 39 / 156 / 468 (ENC-18's whole-range count is meaningless at scale: 108 million at 12×) | 468 at 12× | SCL-05 | ENC-18 replaced | clean | low |
| SCL-06 | No patient matches a patient of another copy on name + date of birth | 0 | SCL-06 | the scale-up creates no false duplicates | clean | low |
| SCL-07 | No orphan patient ID falls in a copy's valid range | 0 | SCL-07 | orphans stay orphaned | clean | low |
| SCL-08 | No orphan bill's encounter ID falls in a copy's valid range | 0 | SCL-08 | orphans stay orphaned | clean | low |
| SCL-09 | No visit belongs to a patient of another copy | 0 | SCL-09 | copies are self-contained; readmissions not inflated | clean | low |
| SCL-10 | All 199 rate and fixed checks pass at 4× and 12× (every rate exactly equal), 5 ID-range checks replaced, 27/27 signal verdicts unchanged | 199 | `scaled_comparison.md` | the scaled data carries every defect at its 1× rate | clean | low |
| SCL-11 | The copies are clones: no new variety, only volume (same value distributions, 318 providers 4× / 12× busier) | n/a | method | timings reflect growth in volume, not new kinds of data | real edge case (limitation) | low |
