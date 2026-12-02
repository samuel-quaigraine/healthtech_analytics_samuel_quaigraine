# Profile: specialties

One row is one clinical specialty (for example Cardiology), shared by every hospital in the network.

- Rows: 12
- ID range: 101 to 112, no gaps
- Dates: none

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| specialty_id | integer | 12 | 0 | 12 | 0 | 101 | 112 | all unique |
| specialty_name | text | 12 | 0 | 12 | 0 | Cardiology | Pulmonology | all unique |

## Values

No column has 10 or fewer distinct values, so here is the whole table, with how often each specialty is used
(from the SPE-04 to SPE-06 detail query in `specialties_checks.sql`):

| ID | Specialty | Departments with this name | Providers | Encounters |
| --- | --- | --- | --- | --- |
| 101 | Cardiology | 3 | 21 | 9,093 |
| 102 | Orthopaedics | 3 | 25 | 10,655 |
| 103 | Paediatrics | 3 | 30 | 13,275 |
| 104 | General Medicine | 3 | 38 | 16,293 |
| 105 | Obstetrics and Gynaecology | 3 | 22 | 9,762 |
| 106 | General Surgery | 3 | 17 | 7,512 |
| 107 | Emergency Medicine | 3 | 28 | 12,067 |
| 108 | Oncology | 2 | 34 | 15,536 |
| 109 | Nephrology | 3 | 28 | 12,116 |
| 110 | Pulmonology | 3 | 28 | 11,997 |
| 111 | Neurology | 2 | 21 | 9,143 |
| 112 | Psychiatry | 2 | 26 | 11,239 |
| | **Total** | 33 | 318 | 138,688 |

## Things to notice

- The table is clean: all six checks (SPE-01 to SPE-06) return 0. See `specialties_findings.md`.
- Every provider (318) and every encounter (138,688) carries one of these 12 specialty IDs: the totals above
  match the full row counts of `providers` and `encounters`.
- Oncology, Neurology and Psychiatry exist in only 2 of the 3 hospitals. That is a real service gap at
  Tema General, recorded under departments, not a specialty problem.
- Names use British spelling (Orthopaedics, Paediatrics, Gynaecology). Keep it as is in reports.

## How to regenerate

```bash
./scripts/psql.sh findings/specialties/specialties_profile.sql > findings/output/specialties_profile.txt
./scripts/psql.sh findings/specialties/specialties_checks.sql  > findings/output/specialties_checks.txt
```
