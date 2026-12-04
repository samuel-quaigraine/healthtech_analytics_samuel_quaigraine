# Profile: encounters

One row is one visit: one patient seen by one provider, from admission to discharge. It is the hub of the
extract: diagnoses, procedures and billing all point to it.

- Rows: 138,688
- ID range: 1000001 to 1138727, with 39 missing IDs (ENC-18)
- Admission dates: 2024-09-01 to 2026-08-31 (24 complete months)
- Discharge dates: 2024-08-31 to 2026-08-31 (the earliest is before the first admission: ENC-10)

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| encounter_id | integer | 138,688 | 0 | 138,688 | 0 | 1000001 | 1138727 | all unique |
| patient_id | integer | 138,688 | 0 | 40,598 | 98,090 | 700001 | 999996 | 704363 (36) |
| provider_id | integer | 138,688 | 0 | 536 | 138,152 | 3001 | 9995 | 3051 (518) |
| department_id | integer | 138,688 | 57,434 | 33 | 81,221 | 201 | 233 | 208 (5,203) |
| visit_type | text | 138,688 | 0 | 3 | 138,685 | emergency | outpatient | outpatient (80,676) |
| admission_date | date | 138,688 | 0 | 730 | 137,958 | 2024-09-01 | 2026-08-31 | 2024-12-09 (229) |
| discharge_date | date | 138,688 | 565 | 731 | 137,392 | 2024-08-31 | 2026-08-31 | 2026-06-15 (229) |
| admission_source | text | 138,688 | 0 | 5 | 138,683 | ambulance | walk_in | walk_in (60,893) |
| discharge_disposition | text | 138,688 | 0 | 6 | 138,682 | against_advice | transferred | home (108,051) |
| specialty_id | integer | 138,688 | 0 | 12 | 138,676 | 101 | 112 | 104 (16,293) |

40,598 distinct patients is more than the 40,520 in `patients`, and 536 distinct providers is more than 318: the
extras are unknown IDs (ENC-01, ENC-02). The maximum patient ID 999996 and provider ID 9995 are among them.

## Values

| visit_type | Encounters |
| --- | --- |
| outpatient | 80,676 |
| inpatient | 29,470 |
| emergency | 28,542 |

| admission_source | Encounters |
| --- | --- |
| walk_in | 60,893 |
| referral | 42,952 |
| ambulance | 16,131 |
| transfer | 11,189 |
| clinic | 7,523 |

| discharge_disposition | Encounters |
| --- | --- |
| home | 108,051 |
| home_health | 9,516 |
| transferred | 8,206 |
| against_advice | 5,264 |
| planned_readmission | 4,961 |
| expired | 2,690 |

**Length of stay** (discharge minus admission, in days, closed visits only)

| visit_type | Closed visits | Average | Median | Min | Max |
| --- | --- | --- | --- | --- | --- |
| emergency | 28,427 | 2.89 | 2 | -4 | 25 |
| inpatient | 29,020 | 2.86 | 2 | -4 | 25 |
| outpatient | 80,676 | 0.00 | 0 | -4 | 0 |

**Department recorded, by period**

| Period | Encounters | Department filled | Department blank |
| --- | --- | --- | --- |
| before 2025-07-01 (2024-09-01 to 2025-06-30) | 57,434 | 0 | 57,434 |
| from 2025-07-01 (to 2026-08-31) | 81,254 | 81,254 | 0 |

**Volume:** 24 months, from 5,523 visits in Sep 2024 to 5,830 in Aug 2026; steady, no missing months (full list
in the profile output). Patients average 3.42 visits (median 2, maximum 36).

## Things to notice

- **Visits after death: 9,400** (ENC-12), for 1,812 of the 2,515 patients with an `expired` visit, up to 721 days
  later (median 221). And **153 patients "die" two to four times** (ENC-21). The `expired` disposition looks less
  trustworthy than the visits that follow it.
- **262 duplicate visits** (ENC-11), 261 of them in the 1135001+ block (ENC-20).
- **180 visits are discharged 1 to 4 days before they were admitted** (ENC-10).
- **565 visits are open** (ENC-07): 253 admitted in Aug 2026 (likely still in hospital) and 312 older ones that were
  never closed (ENC-08). All 565 already have a discharge disposition (ENC-09), including 11 marked `expired`.
- 1,439 visits start before the same patient's previous visit ended (ENC-14); 1,543 if compared with any earlier visit.
- 139 visits happen before the patient was born (ENC-13).
- 95 visits belong to 92 unknown patients (IDs 999000–999996) and 240 to 218 unknown providers (IDs 9001–9995)
  (ENC-01, ENC-02).
- The visit's own specialty differs from its provider's on 1,397 visits (ENC-16), and its department's name differs
  from its specialty on 2,681 (ENC-17). See the specialty attribution topic.
- Department is blank on every visit before 2025-07-01 and filled on every visit after (ENC-03, ENC-04), exactly as
  the schema comment says.
- Outpatient visits end on the day they start, except 102 that are discharged before admission. Those are reversed
  stays already counted in ENC-10 (ENC-15).
- Emergency stays average as long as inpatient ones: 2.89 vs 2.86 days over all closed visits (the table above), and
  2.90 vs 2.87 days once the reversed stays (ENC-10) are left out (ENC-22, FLD-17). Both readings say the same thing:
  the two visit types are not told apart by length of stay.

## How to regenerate

```bash
./scripts/psql.sh findings/encounters/encounters_profile.sql > findings/output/encounters_profile.txt
./scripts/psql.sh findings/encounters/encounters_checks.sql  > findings/output/encounters_checks.txt
```
