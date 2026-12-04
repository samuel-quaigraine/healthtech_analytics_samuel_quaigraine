# Profile: diagnoses

One row is one ICD-10 diagnosis (a coded condition) recorded on one visit. A visit can carry 1 to 6 of them.

- Rows: 255,612
- ID range: 4000001 to 4255612, no gaps
- Visits with a diagnosis: 135,882 (encounter IDs 1000001 to 1136302)
- Diagnosis dates: 2024-09-01 to 2026-08-31

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| diagnosis_id | integer | 255,612 | 0 | 255,612 | 0 | 4000001 | 4255612 | all unique |
| encounter_id | integer | 255,612 | 0 | 135,882 | 119,730 | 1000001 | 1136302 | 1019934 (6) |
| icd10_code | text | 255,612 | 0 | 37 | 255,575 | A09 | Z3800 | I10 (12,814) |
| icd10_description | text | 255,612 | 0 | 20 | 255,592 | Cerebral infarction, unspecified | Urinary tract infection, site not specified | Malignant neoplasm … right female breast (13,498) |
| is_primary | boolean | 255,612 | 0 | 2 | 255,610 | false | true | true (137,399) |
| diagnosed_at | date | 255,612 | 0 | 730 | 254,882 | 2024-09-01 | 2026-08-31 | 2025-02-25 (441) |

The code has 37 values but the description only 20: the code column holds two spellings of most conditions.

## Values

| is_primary | Rows | Share |
| --- | --- | --- |
| false | 118,213 | 46.2% |
| true | 137,399 | 53.8% |

**The 20 conditions** (clean code = dot restored after the 3rd character, e.g. I639 → I63.9)

| Clean code | Condition | Rows | Stored correctly | Stored without dot |
| --- | --- | --- | --- | --- |
| A09 | Infectious gastroenteritis and colitis | 12,729 | 12,729 | 0 |
| B50.9 | Plasmodium falciparum malaria, unspecified | 12,776 | 11,866 | 910 |
| C50.911 | Malignant neoplasm of unspecified site of right female breast | 13,498 | 12,641 | 857 |
| D57.1 | Sickle-cell disease without crisis | 12,709 | 11,808 | 901 |
| E11.9 | Type 2 diabetes mellitus without complications | 12,741 | 11,907 | 834 |
| E78.5 | Hyperlipidaemia, unspecified | 12,725 | 11,818 | 907 |
| F32.9 | Major depressive disorder, single episode | 12,766 | 11,914 | 852 |
| I10 | Essential (primary) hypertension | 12,814 | 12,814 | 0 |
| I50.9 | Heart failure, unspecified | 12,844 | 11,933 | 911 |
| I63.9 | Cerebral infarction, unspecified | 12,748 | 11,890 | 858 |
| J18.9 | Pneumonia, unspecified organism | 12,757 | 11,851 | 906 |
| J44.9 | Chronic obstructive pulmonary disease, unspecified | 12,709 | 11,812 | 897 |
| J45.909 | Unspecified asthma, uncomplicated | 12,693 | 11,808 | 885 |
| K35.80 | Unspecified acute appendicitis | 12,555 | 11,627 | 928 |
| N18.3 | Chronic kidney disease, stage 3 | 12,825 | 11,955 | 870 |
| N39.0 | Urinary tract infection, site not specified | 12,767 | 11,871 | 896 |
| O80 | Encounter for full-term uncomplicated delivery | 12,614 | 12,614 | 0 |
| R07.9 | Chest pain, unspecified | 12,860 | 11,912 | 948 |
| S72.001A | Fracture of unspecified part of neck of right femur | 12,776 | 11,891 | 885 |
| Z38.00 | Single liveborn infant, delivered vaginally | 12,706 | 11,837 | 869 |

**Diagnoses per visit**

| Diagnoses on the visit | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | --- | --- | --- | --- | --- | --- |
| Visits | 59,615 | 43,095 | 23,197 | 9,664 | 306 | 5 |

## Things to notice

- **15,114 rows (6%) lost their dot** (DIA-01), giving 17 extra spellings (DIA-02): 37 stored codes for 20
  conditions. Code and description always agree once the dot is restored (DIA-03), so the fix is safe.
- 2,100 rows are exact copies (DIA-04). Restoring the dot adds no further repeats (DIA-05 = DIA-04).
- 1,515 visits have more than one primary diagnosis (DIA-06); after removing the copies, 362 remain (DIA-07).
  No visit lacks a primary (DIA-08).
- All 314 diagnoses dated outside their visit (DIA-10) sit on visits discharged before they were admitted
  (ENC-10): the visit's dates are wrong, not the diagnosis date.
- 2,806 visits have no diagnosis at all (DIA-11): see the relationships topic.
- **Codes ignore the patient's sex and age.** Delivery (O80) and female breast cancer (C50.911) each land on
  patients coded male about 41% of the time, the same as the male share of all patients (DIA-12, DIA-13). The
  newborn code Z38.00 is on a patient over 1 year old in 12,631 of 12,695 cases (DIA-15).
- The 20 conditions have almost identical counts (12,555 to 13,498 rows each), which is unusual for real clinical
  data. Tested formally in field reliability (FLD-30 to FLD-35).

## How to regenerate

```bash
./scripts/psql.sh findings/diagnoses/diagnoses_profile.sql > findings/output/diagnoses_profile.txt
./scripts/psql.sh findings/diagnoses/diagnoses_checks.sql  > findings/output/diagnoses_checks.txt
```
