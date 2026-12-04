# Profile: patients

One row is one registered patient. The same real person can appear more than once (see PAT-01).

- Rows: 40,520
- ID range: 700001 to 740520, no gaps. 700001–740000 (40,000 rows) is the main block; 740001–740520 (520 rows)
  is a separate block that looks like a second import (PAT-14).
- Registration dates: 2017-10-28 to 2024-09-01
- Birth years: 1860 to 2027 (both impossible ends, PAT-07 and PAT-08)

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| patient_id | integer | 40,520 | 0 | 40,520 | 0 | 700001 | 740520 | all unique |
| first_name | text | 40,520 | 0 | 56 | 40,464 | 3 characters | 8 characters | one name used 1,512 times |
| last_name | text | 40,520 | 0 | 50 | 40,470 | 4 characters | 9 characters | one name used 1,683 times |
| date_of_birth | date | 40,520 | 0 | 22,908 | 17,612 | 1860 (year) | 2027 (year) | one date shared by 8 patients |
| sex | text | 40,520 | 3,372 | 9 | 37,139 | 1 | U | F (6,713) |
| city | text | 40,520 | 0 | 7 | 40,513 | Accra | Tema | Tamale (5,871) |
| region | text | 40,520 | 0 | 10 | 40,510 | Ashanti | Western | Bono (4,142) |
| registered_at | date | 40,520 | 0 | 2,501 | 38,019 | 2017-10-28 | 2024-09-01 | 2020-08-13 (31) |

Only 56 first names and 50 last names cover 40,520 people. Names and birth dates are profiled as lengths, years and
counts, so no patient's name or date of birth appears in this repository. Names written in capitals come from the
740001+ block's formatting (PAT-03).

## Values

**sex as stored**

| F | M | f | m | Female | U | 1 | (blank) | Male | 2 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 6,713 | 6,557 | 3,511 | 3,467 | 3,431 | 3,403 | 3,375 | 3,372 | 3,354 | 3,337 |

**sex after the ISO 5218 mapping** (the international code: 1 = male, 2 = female; so 1/M/m/Male → M,
2/F/f/Female → F, U and blank → Unknown)

| F | M | Unknown |
| --- | --- | --- |
| 16,992 | 16,753 | 6,775 |

**city**

| Accra | Cape Coast | Ho | Kumasi | Takoradi | Tamale | Tema |
| --- | --- | --- | --- | --- | --- | --- |
| 5,801 | 5,642 | 5,804 | 5,862 | 5,803 | 5,871 | 5,737 |

**region**

| Ashanti | Bono | Central | Eastern | Greater Accra | Northern | Upper East | Upper West | Volta | Western |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 4,116 | 4,142 | 3,976 | 4,097 | 4,030 | 4,088 | 4,038 | 3,946 | 4,053 | 4,034 |

**ID blocks**

| Block | Patients | Duplicate copies (PAT-01) | Name + DOB matches (PAT-02) | Badly typed names (PAT-03) |
| --- | --- | --- | --- | --- |
| below 740001 | 40,000 | 0 | 77 | 0 |
| 740001 and above | 520 | 424 | 0 | 380 |

## Things to notice

- **424 patients are stored twice** (PAT-01). Every copy is in the 740001+ block, and every copy has visits of its
  own: 1,584 encounters sit on the copies and 1,395 on their originals. One person's history is split across two
  IDs, which hides readmissions (Q3) and inflates distinct patients (Q1).
- 77 patients (39 groups of 2 or 3) share name and birth date with someone but differ in another detail (PAT-02).
  They're all in the main block. Could be one person or two: don't merge.
- 380 names have the wrong capitals or extra spaces (PAT-03), all in the 740001+ block.
- sex is written 9 ways plus blank (PAT-04, PAT-05). After the ISO 5218 mapping, 6,775 are Unknown (PAT-06).
  Whether the mapped value means anything is tested in field reliability (FLD-01, FLD-02: it does not).
- 1,715 patients with an impossible birth date: 28 after the end of the data (latest in 2027), 70 before 1900
  (earliest in 1860), 1,645 after the registration date (PAT-07 to PAT-09). The checks overlap: the 28 future
  dates are also after registration, so the three counts add up to 1,743 but cover 1,715 patients (the "any of the
  three" row in `findings/output/patients_checks.txt`).
- **City and region disagree for 36,452 patients (90%)** (PAT-10). Every city appears in all 10 regions in
  roughly equal numbers (see the crosstab in `patients_checks.sql`): region can't be trusted.
- 14 patients have no encounters (PAT-11), which is normal for a two-year window.

## How to regenerate

```bash
./scripts/psql.sh findings/patients/patients_profile.sql > findings/output/patients_profile.txt
./scripts/psql.sh findings/patients/patients_checks.sql  > findings/output/patients_checks.txt
```
