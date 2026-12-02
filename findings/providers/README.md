# Profile: providers

One row is one provider (a doctor) with their specialty and their **current** department. No history of past
departments is kept.

- Rows: 318
- ID range: 3001 to 3318, no gaps
- Hire dates: 2013-09-25 to 2024-07-29, all before the data window (Sep 2024 to Aug 2026)

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| provider_id | integer | 318 | 0 | 318 | 0 | 3001 | 3318 | all unique |
| full_name | text | 318 | 0 | 259 | 59 | Dr. Abena Amoah | Dr. Zuwera Yeboah | Dr. Esi Amoah (3) |
| specialty_id | integer | 318 | 0 | 12 | 306 | 101 | 112 | 104 General Medicine (38) |
| department_id | integer | 318 | 0 | 33 | 285 | 201 | 233 | 208 Oncology, Ridge Memorial (19) |
| npi | text | 318 | 0 | 318 | 0 | 1003300095 | 1997872916 | all unique |
| active | boolean | 318 | 0 | 2 | 316 | false | true | true (306) |
| hired_at | date | 318 | 0 | 301 | 17 | 2013-09-25 | 2024-07-29 | 2020-07-29 (3) |

## Values

| active | Providers |
| --- | --- |
| false | 12 |
| true | 306 |

| Title (first word of the name) | Providers |
| --- | --- |
| Dr. | 318 |

| Hire year | 2013 | 2014 | 2015 | 2016 | 2017 | 2018 | 2019 | 2020 | 2021 | 2022 | 2023 | 2024 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Providers | 12 | 25 | 35 | 35 | 25 | 22 | 30 | 32 | 22 | 29 | 36 | 15 |

Providers per specialty are in `findings/specialties/README.md`; providers per department in
`findings/departments/README.md`.

## Things to notice

- 259 distinct names for 318 providers. Two pairs share name, specialty and department (PRO-01, 4 rows); 108 rows
  share a name but differ in specialty or department (PRO-02). Neither group should be merged on name alone.
- The NPI is unique (PRO-04) and well formed (PRO-05), but 290 of 318 fail the official check digit (PRO-03): it
  is synthetic and can't identify a person.
- All 12 inactive providers saw patients in the last 30 days of data (PRO-06, PRO-07). Don't filter on `active`.
- Every provider has a valid specialty and department, and their specialty always matches their current
  department's name (PRO-08 to PRO-10).
- Every provider is titled "Dr." (PRO-11): no nurses or physician assistants appear.
- Nobody sees patients before being hired; the shortest gap from hire to first visit is 35 days (PRO-12, PRO-13).
- Every provider has encounters (PRO-14).

## How to regenerate

```bash
./scripts/psql.sh findings/providers/providers_profile.sql > findings/output/providers_profile.txt
./scripts/psql.sh findings/providers/providers_checks.sql  > findings/output/providers_checks.txt
```
