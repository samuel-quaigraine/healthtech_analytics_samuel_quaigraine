# Profile: departments

One row is one department in one hospital (for example Cardiology at Ridge Memorial Hospital).

- Rows: 33
- ID range: 201 to 233, no gaps
- Hospitals: 3 (IDs 1 to 3)
- Dates: none

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| department_id | integer | 33 | 0 | 33 | 0 | 201 | 233 | all unique |
| department_name | text | 33 | 0 | 12 | 21 | Cardiology | Pulmonology | Cardiology (3) |
| hospital_id | integer | 33 | 0 | 3 | 30 | 1 | 3 | 1 (12) |
| hospital_name | text | 33 | 0 | 3 | 30 | Korle Teaching Hospital | Tema General Hospital | Korle Teaching Hospital (12) |

(Most common ties are broken by the smallest value: hospitals 1 and 2 both have 12 departments.)

## Values

| Hospital ID | Hospital | Departments |
| --- | --- | --- |
| 1 | Ridge Memorial Hospital | 12 |
| 2 | Korle Teaching Hospital | 12 |
| 3 | Tema General Hospital | 9 |

Department names are the 12 specialty names. Ridge Memorial and Korle Teaching have all 12; Tema General has
no Oncology, Neurology or Psychiatry (DEP-07). Per-department providers and encounters are in the DEP-10 / DEP-11
detail query of `departments_checks.sql`: they total 318 providers (all of them) and 81,254 encounters (every
encounter that has a department; the other 57,434 have none, see encounters).

## Things to notice

- Hospital ID and hospital name always agree, both ways (DEP-03, DEP-04 = 0), so the repeated hospital name is
  redundant but safe (DEP-08).
- Tema General Hospital has 9 departments, not 12 (DEP-07). That is a real service gap, not missing rows.
- Every department name matches a specialty name (DEP-06 = 0), so department → specialty can be joined by name.
- Every department has providers today and appears on encounters (DEP-10, DEP-11 = 0).

## How to regenerate

```bash
./scripts/psql.sh findings/departments/departments_profile.sql > findings/output/departments_profile.txt
./scripts/psql.sh findings/departments/departments_checks.sql  > findings/output/departments_checks.txt
```
