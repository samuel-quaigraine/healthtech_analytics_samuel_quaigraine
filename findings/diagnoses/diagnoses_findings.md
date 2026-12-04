# Findings: diagnoses

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| DIA-01 | 15,114 codes (6%) are stored without their dot (I639 instead of I63.9) | 15,114 | DIA-01 + detail | **Q2:** 17 conditions would each appear twice, with about 7% of their pairs under the second spelling | bug | high |
| DIA-02 | 37 stored codes cover 20 conditions: 17 extra spellings | 17 | DIA-02 + detail | Q2, same as DIA-01 | bug | high |
| DIA-03 | Once the dot is restored, each code has exactly one description | 0 | DIA-03 | none; makes the dot fix safe | clean | low |
| DIA-04 | 2,100 rows are exact copies of another row (identical apart from the ID) | 2,100 | DIA-04 | Q2: double-counts the copied diagnosis's pairs, unless pairs are counted as distinct visits | bug | medium |
| DIA-05 | Restoring the dot adds no repeats beyond the exact copies | 2,100 | DIA-05 | as DIA-04 | bug | medium |
| DIA-06 | 1,515 visits have more than one primary diagnosis (3,032 rows) | 1,515 | DIA-06 + detail | Q2 if it uses primary diagnoses only | bug | medium |
| DIA-07 | After removing the copies, 362 visits still have more than one primary (724 rows) | 362 | DIA-07 + detail | Q2 if it uses primary diagnoses only | bug | low |
| DIA-08 | Every visit with diagnoses has at least one primary | 0 | DIA-08 | none | clean | low |
| DIA-09 | Every diagnosis belongs to an existing visit | 0 | DIA-09 | none | clean | low |
| DIA-10 | 314 diagnoses are dated outside their visit; all 314 are on visits discharged before admitted (ENC-10) | 314 | DIA-10 + detail | Q2 none (the pairing is by visit, not date). The visit's dates are wrong, not the diagnosis date | bug (in encounters) | low |
| DIA-11 | 2,806 visits have no diagnosis | 2,806 | DIA-11 | Q2: these visits can't form pairs; Q1, Q3 if they're not real visits (relationships topic) | unclear | medium |
| DIA-12 | 5,142 delivery (O80) diagnoses are on patients coded male (ISO 5218); 4,117 without counting the code '1' | 5,142 | DIA-12 + detail | Q2 lists impossible combinations as if real. O80 lands on men 40.8% of the time, the same as men's share of all patients: the code ignores sex, and sex itself may be noise (FLD-01, FLD-02) | bug (code or sex) | low |
| DIA-13 | 5,548 female breast cancer (C50.911) diagnoses are on patients coded male; 4,464 without the code '1' | 5,548 | DIA-13 + detail | as DIA-12; 41.1% male | bug (code or sex) | low |
| DIA-14 | 5,890 delivery (O80) diagnoses are on patients under 10 or over 60 | 5,890 | DIA-14 | Q2 lists implausible combinations as if real | bug (code more likely than birth date) | low |
| DIA-15 | The newborn code Z38.00 is on a patient over 1 year old in 12,631 of 12,695 cases (99.5%) | 12,631 | DIA-15 | as DIA-14. Only 1,715 patients have impossible birth dates (PAT-07 to PAT-09), so the code is the likely problem | bug (code) | low |
| DIA-16 | No code, description, primary flag or date is missing | 0 | DIA-16 | none | clean | low |
| DIA-17 | Every clean code has a valid ICD-10 shape | 0 | DIA-17 | none | clean | low |
| DIA-18 | The codes ignore the patient's sex, not only the unreliable sex column: delivery and female breast cancer land on patients with men's first names 42.9% and 43.5% of the time, the same as every other code (43.5%). So DIA-12 and DIA-13 are a code problem, not just a sex problem (see FLD-30 to FLD-32) | 226,312 | FLD-32 | Q2: a condition's patients are not the patients it implies | no signal (unreliable) | medium |
| DIA-19 | The codes ignore age: newborn (Z38.00) and delivery (O80) codes have the same age spread as every other code, only 0.5–0.6% under age 1 (see FLD-33 to FLD-35) | 253,332 | FLD-35 | as DIA-18 | no signal (unreliable) | medium |
| DIA-20 | Conditions barely depend on visit type: 19 of 20 are 20.2–21.8% inpatient, appendicitis and femur fracture included; only breast cancer leans inpatient (25.9%) (see FLD-36) | 253,512 | FLD-36 | Q2: outside breast cancer, conditions say nothing about the kind of care | no signal (unreliable), except C50.911 | medium |

Risk ranking: DIA-01 and DIA-02 are high risk for Q2 but have a simple, safe fix (restore the dot). The copies
(DIA-04) only matter if pairs are counted per row instead of per distinct visit. The sex and age contradictions
(DIA-12 to DIA-15) are large but low risk for the four questions: no question filters by sex or age, and Q2 reports
which codes occur together, not whether they make clinical sense. They do show the codes were not assigned with
the patient in mind, which belongs in the findings memo's caveats.

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Two codes for one condition | Same code, dot dropped by one source system; descriptions match | DIA-03: 0 |
| Diagnoses dated outside their visit | The visit's own dates are reversed; the diagnosis date is fine | DIA-10: all 314 on ENC-10 visits |
