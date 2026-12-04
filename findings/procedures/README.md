# Profile: procedures

One row is one CPT procedure (a coded treatment or test) performed on one visit, by one provider. A visit can have
0 to 3 of them.

- Rows: 126,377
- ID range: 6000001 to 6126377, no gaps
- Visits with a procedure: 84,536 (encounter IDs 1000001 to 1136302)
- Procedure dates: 2024-09-01 to 2026-09-21 (three weeks past the end of the data: PRC-07)

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| procedure_id | integer | 126,377 | 0 | 126,377 | 0 | 6000001 | 6126377 | all unique |
| encounter_id | integer | 126,377 | 0 | 84,536 | 41,841 | 1000001 | 1136302 | 1000028 (3) |
| cpt_code | text | 126,377 | 0 | 15 | 126,362 | 27130 | 99285 | 96413 (9,222) |
| cpt_description | text | 126,377 | 0 | 15 | 126,362 | Chemotherapy administration, intravenous infusion | Total hip arthroplasty | Chemotherapy administration, intravenous infusion (9,222) |
| performed_at | date | 126,377 | 0 | 746 | 125,631 | 2024-09-01 | 2026-09-21 | 2025-01-18 (221) |
| provider_id | integer | 126,377 | 0 | 318 | 126,059 | 3001 | 3318 | 3172 (476) |

## Values

| CPT code | Procedure | Rows | % on inpatient visits |
| --- | --- | --- | --- |
| 27130 | Total hip arthroplasty | 8,383 | 21.0 |
| 31500 | Intubation, endotracheal, emergency procedure | 8,289 | 22.3 |
| 36415 | Collection of venous blood by venipuncture | 8,454 | 21.7 |
| 44970 | Laparoscopic appendectomy | 8,278 | 21.5 |
| 50590 | Lithotripsy, extracorporeal shock wave | 8,355 | 21.4 |
| 59400 | Routine obstetric care including antepartum care and vaginal delivery | 8,434 | 20.7 |
| 71046 | Radiologic examination, chest, 2 views | 8,345 | 20.4 |
| 80053 | Comprehensive metabolic panel | 8,245 | 21.2 |
| 85025 | Complete blood count with differential | 8,374 | 20.9 |
| 90471 | Immunisation administration | 8,342 | 20.9 |
| 90837 | Psychotherapy, 60 minutes | 8,531 | 21.5 |
| 93000 | Electrocardiogram, routine, with interpretation | 8,275 | 20.9 |
| 96413 | Chemotherapy administration, intravenous infusion | 9,222 | 28.6 |
| 99213 | Office/outpatient visit, established patient, low complexity | 8,506 | 20.4 |
| 99285 | Emergency department visit, high complexity | 8,344 | 20.4 |

21.2% of all visits are inpatient (29,470 of 138,688), so every code except chemotherapy sits at that baseline.

| Procedures on the visit | 1 | 2 | 3 |
| --- | --- | --- | --- |
| Visits | 52,146 | 22,939 | 9,451 |

## Things to notice

- The table's structure is clean: 15 codes, each with exactly one description (PRC-01), no copies (PRC-02,
  PRC-03), no orphans (PRC-04, PRC-05), nothing missing or malformed (PRC-11, PRC-12).
- All 159 procedures dated outside their visit (PRC-06) are on visits discharged before admitted (ENC-10), the same
  pattern as diagnoses: the visit's dates are wrong.
- 112 procedures are dated after the end of the data, up to 2026-09-21 (PRC-07). All are on visits still open,
  admitted in the last weeks; up to 25 days after admission.
- 208 procedures were performed by someone other than the visit's provider (PRC-08, 0.16%). **Every one is on a
  visit whose provider is unknown** (ENC-02): on visits with a known provider, performer and provider always match.
  144 of the 240 unknown-provider visits have a procedure by a known provider.
- 54,152 visits have no procedure (PRC-09), which is normal: many consultations need none.
- 3,390 obstetric delivery (59400) procedures are on patients coded male (PRC-10), 40.2%: the code ignores sex, as with the
  diagnosis codes.
- Procedures barely depend on visit type: chemotherapy (96413) is the only exception, 28.6% on inpatient visits
  against about 21% for the rest. Even hip replacements (27130) are on an inpatient visit only 21.0% of the time,
  the same as a blood draw; tested formally in field reliability (FLD-39).

## How to regenerate

```bash
./scripts/psql.sh findings/procedures/procedures_profile.sql > findings/output/procedures_profile.txt
./scripts/psql.sh findings/procedures/procedures_checks.sql  > findings/output/procedures_checks.txt
```
