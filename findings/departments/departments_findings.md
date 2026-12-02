# Findings: departments

No data errors. Two checks find rows, and both are real features of the data rather than defects.

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| DEP-01 | No department name is missing or blank | 0 | DEP-01 | none | clean | low |
| DEP-02 | No hospital ID or name is missing | 0 | DEP-02 | none | clean | low |
| DEP-03 | Each hospital ID has exactly one hospital name | 0 | DEP-03 | none | clean | low |
| DEP-04 | Each hospital name has exactly one hospital ID | 0 | DEP-04 | none | clean | low |
| DEP-05 | No department name appears twice in the same hospital | 0 | DEP-05 | none | clean | low |
| DEP-06 | Every department name is one of the 12 specialty names | 0 | DEP-06 | none | clean | low |
| DEP-07 | Tema General Hospital has no Oncology, Neurology or Psychiatry department | 3 | DEP-07 | Q1, Q3, Q4: those three specialties show no Tema General activity. Correct, but say so in reports | real edge case | low |
| DEP-08 | The hospital name is stored on every department row instead of in its own table | 30 | DEP-08 | none today (DEP-03/04 show it is consistent). A rename would have to change many rows | real edge case | low |
| DEP-09 | No name has extra spaces or is written in all capitals or all lower case | 0 | DEP-09 | none | clean | low |
| DEP-10 | Every department has at least one provider assigned today | 0 | DEP-10 | none | clean | low |
| DEP-11 | Every department appears on encounters | 0 | DEP-11 | none | clean | low |

For the reporting layer, the department dimension should carry the hospital as an attribute (hospital ID and
name), which is how the source already stores it.

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Tema General has only 9 departments | No Neurology, Oncology or Psychiatry service there | DEP-07: 3 |
| Hospital name repeated 30 extra times | Redundant, but always consistent with the hospital ID | DEP-08: 30; DEP-03, DEP-04: 0 |
