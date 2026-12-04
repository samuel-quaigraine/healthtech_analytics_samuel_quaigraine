# Findings: patients

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| PAT-01 | 424 patients are stored twice under a new ID (same cleaned name, birth date, sex, city, region and registration date). All copies are in the 740001+ block, and all 424 have their own visits: 1,584 encounters on the copies, 1,395 on the originals | 424 | PAT-01 + detail | **Q3:** a return visit filed under the copy is invisible as a readmission of the original. **Q1:** distinct patients over-counted by up to 424 | bug | high |
| PAT-02 | 77 patients (39 groups of 2–3) share name and birth date with another patient but differ in sex, city, region or registration date. All in the main block | 77 | PAT-02 + detail | Q1, Q3 only if they are in fact the same people; can't be proven | unclear | low |
| PAT-03 | 380 names have wrong capitals or extra spaces (e.g. a first name in all capitals, trailing spaces). All in the 740001+ block | 380 | PAT-03 | none directly; defeats exact-match de-duplication unless names are cleaned first | bug | low |
| PAT-04 | sex is written 9 different ways (F, M, f, m, Female, Male, 1, 2, U); 23,878 filled-in values aren't plain M or F | 23,878 | PAT-04 | none of Q1–Q4 uses sex | bug | low |
| PAT-05 | sex is blank for 3,372 patients | 3,372 | PAT-05 | none of Q1–Q4 uses sex | unclear | low |
| PAT-06 | After the ISO 5218 mapping, 6,775 patients are Unknown (U or blank) | 6,775 | PAT-06 | none of Q1–Q4 uses sex; limits any sex-based check of diagnoses | real edge case | low |
| PAT-07 | 28 patients are born after the end of the data (latest in 2027) | 28 | PAT-07 + detail | none of Q1–Q4 uses age | bug | low |
| PAT-08 | 70 patients are born before 1900 (earliest in 1860) | 70 | PAT-08 + detail | none of Q1–Q4 uses age | bug | low |
| PAT-09 | 1,645 patients are born after the date they were registered (by up to 3,529 days) | 1,645 | PAT-09 + detail | none of Q1–Q4 uses age | bug | low |
| PAT-10 | City and region disagree for 36,452 patients (90%); every city appears in all 10 regions in near-equal numbers | 36,452 | PAT-10 + crosstab | none of Q1–Q4 uses geography; region is unusable for any future geographic report | bug | low |
| PAT-11 | 14 patients have no encounters | 14 | PAT-11 | none | real edge case | low |
| PAT-12 | No registration date is missing or after the end of the data | 0 | PAT-12 | none | clean | low |
| PAT-13 | No patient is missing a first name, last name, birth date, city or region | 0 | PAT-13 | none | clean | low |
| PAT-14 | 520 patients sit in a separate ID block (740001–740520): 424 are duplicates (PAT-01) and it holds all 380 badly typed names (PAT-03). The other 96 match an older patient on name only, never on name and birth date, so they look like genuinely new patients | 520 | PAT-14 + detail | Q1, Q3 through PAT-01 | unclear | medium |
| PAT-15 | Sex is independent of first name: the share of men's names is 43.6% (M), 44.0% (F) and 44.3% (Unknown) after ISO 5218 mapping, and 42.2–45.3% across the ten raw spellings. The column carries no information (see FLD-01, FLD-02) | 36,254 | FLD-01, FLD-02 | none of Q1–Q4 uses sex; sex-based plausibility checks are inconclusive | no signal (unreliable) | low |
| PAT-16 | Region is independent of city: every city spreads evenly over all 10 regions (see FLD-03, FLD-04) | 40,520 | FLD-03, FLD-04 | none of Q1–Q4 uses geography | no signal (unreliable) | low |
| PAT-17 | 81% of Paediatrics visits are by adults, and Paediatrics visits are no more often children than other visits (19.2% vs 18.4% under 18) (see FLD-06, FLD-07) | 10,716 | FLD-06, FLD-07 | Q1, Q3, Q4: the specialty label doesn't reflect the patient's age | no signal (unreliable) | medium |

Risk ranking: PAT-01 is the only high-risk finding, because readmissions (Q3) are counted per patient ID.
Sex, birth date, city and region are badly broken (PAT-04 to PAT-10), but **no Q1–Q4 answer depends on them**, so
they're low risk despite the large counts. Sex and region independence (the "no signal" test) is checked in field
reliability (FLD-01 to FLD-04) and recorded here as PAT-15 and PAT-16.

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Patients with no visits | Registered before the window or never seen in it; normal | PAT-11: 14 |
| Many patients with the same name | Only 56 first names and 50 last names in the extract; a shared name proves nothing | profile; PAT-02 needs name **and** birth date |
| Sex coded 1 and 2 | ISO 5218 codes (1 = male, 2 = female), not errors in themselves | PAT-04 |
