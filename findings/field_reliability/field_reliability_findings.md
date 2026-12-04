# Findings: field reliability

Verdicts: **signal (good)** = the two fields are related as they should be; **contradiction (bug)** = two fields
that should agree don't; **no signal (unreliable)** = two fields that should be related are independent in this
extract (Cramér's V below 0.05 and every group within 3 percentage points of the overall share), so at least one
of them carries no information. "Independent in this extract" is what the numbers show; it does not prove the
values were generated at random.

Risk follows the four questions: a column that no Q1–Q4 answer depends on is **low risk even if it is completely
unreliable**.

Where the rule technically says "signal" but the whole effect comes from one code or one small cluster, the verdict
says so ("no signal, except …") rather than repeating the rule's label. The full per-column verdicts are in
`column_reliability.md`; the proposed fixes in `cleaning_rules.md`. Each table's checks are in
`field_reliability_<table>.sql`.

## patients

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-01 | Sex carries no information: after ISO 5218 mapping, the share of men's first names is 43.6% (M), 44.0% (F) and 44.3% (Unknown), and 42.2–45.3% across the ten raw spellings. V = 0.0049, largest gap 0.40 points | 36,254 | FLD-01 + crosstab | none of Q1–Q4 uses sex; makes every sex-based plausibility check (DIA-12, DIA-13, PRC-10) inconclusive | no signal (unreliable) | low |
| FLD-02 | No single raw spelling carries the signal either: '1', 'M', 'Male', 'F', '2'… all sit at 42.2–45.3% men's names. V = 0.0185, largest gap 1.71 points | 36,254 | FLD-02 + crosstab | as FLD-01 | no signal (unreliable) | low |
| FLD-03 | City and region disagree for 36,452 patients (90%) | 36,452 | FLD-03 | none of Q1–Q4 uses geography | contradiction (bug) | low |
| FLD-04 | Region is independent of city: each city's patients are spread over all 10 regions, 8.7–10.8% in each; the correct region gets 9.4–10.6%. V = 0.0157, largest gap 1.03 points. Region is the likely noise (city has 7 plausible values; region shows no pattern at all) | 40,520 | FLD-04 + crosstab | none of Q1–Q4 uses geography | no signal (unreliable) | low |
| FLD-05 | 1,645 patients are born after their registration date (4%) | 1,645 | FLD-05 | none of Q1–Q4 uses age | contradiction (bug) | low |
| FLD-06 | 10,716 Paediatrics visits are by patients aged 18 or over: 81% of all Paediatrics visits | 10,716 | FLD-06 + crosstab | Q1, Q3, Q4 group by specialty: "Paediatrics" doesn't mean "children" in this extract | contradiction (bug) | medium |
| FLD-07 | Paediatrics visits are no more often children than any other visit: 19.2% under 18 vs 18.4% for other specialties. V = 0.0058, largest gap 0.69 points. Either the visit specialty or the birth date ignores the patient; diagnosis codes also ignore age (DIA-14, DIA-15), so the clinical fields look assigned without regard to the patient | 138,593 | FLD-07 + crosstab | as FLD-06; can't say which field is wrong | no signal (unreliable) | medium |

## providers

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-08 | Every provider's specialty matches their current department's name | 0 | FLD-08 | none | signal (good) | low |
| FLD-09 | Provider specialty and current department name agree perfectly: V = 1.0000. A positive control: the test does detect a real link when there is one, which makes the "no signal" verdicts more credible | 318 | FLD-09 | none | signal (good) | low |
| FLD-10 | All 12 inactive providers have visits in the last 30 days of data | 12 | FLD-10 | Q1, Q3, Q4 if anyone filters on `active` | contradiction (bug) | medium |
| FLD-11 | The active flag says nothing about activity: every one of the 318 providers has visits in the last 30 days (so V can't be computed); inactive providers average 15.1 such visits, active ones 17.8. The flag is treated as unreliable | 318 | FLD-11 + crosstab | as FLD-10 | unclear | medium |
| FLD-12 | No visit is dated before its provider's hire date; hire dates are consistent with activity | 0 | FLD-12 | none | signal (good) | low |
| FLD-13 | No provider is titled anything other than "Dr.": no nurses or physician assistants (an assumption to test: the brief does not say which staff are included) | 0 | FLD-13 | Q1 counts doctor-led visits only, if other staff exist | unclear | low |
| FLD-14 | 3,649 visits from 2025-07-01 (4.5%) are recorded in a department other than the provider's current one; they belong to 29 providers, and 2,798 are in another hospital | 3,649 | FLD-14 + summary | the raw evidence of department moves (provider history); none on Q1–Q4 directly | signal (good) | low |
| FLD-15 | The visit's department follows the provider's current department on 95.5% of visits: V = 0.9551. The encounter department column is reliable | 81,106 | FLD-15 + summary | makes provider history from July 2025 recoverable | signal (good) | low |

## encounters

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-16 | Visit type does decide length of stay overall: V = 0.6021. But all of the signal comes from outpatient visits, which are always same-day (100% at 0 days) | 137,943 | FLD-16 + crosstab | none | signal (good) | low |
| FLD-17 | Emergency and inpatient stays are indistinguishable: 18.5% vs 17.8% same-day, 43.9% vs 45.4% at 1–2 days, average 2.90 vs 2.87 days. V = 0.0156, largest gap 0.75 points | 57,369 | FLD-17 + crosstab | **Q1** reports emergency and inpatient separately, but the label doesn't reflect a different kind of stay; **Q3** if index visits are limited to inpatient stays | no signal (unreliable) | medium |
| FLD-18 | 9,476 outpatient visits arrived by ambulance: 11.7% of outpatient visits, the same share as emergencies (11.6%) | 9,476 | FLD-18 + crosstab | Q1 visit-type mix questionable | contradiction (bug) | low |
| FLD-19 | Admission source barely depends on visit type: ambulance 11.3–11.7% for every type. V = 0.0407, largest gap 2.29 points, close to the line: the one weak pattern is clinic arrivals, 7.7% for inpatient vs about 4.8% otherwise | 138,688 | FLD-19 + crosstab | none of Q1–Q4 uses admission source directly | no signal (unreliable) | low |
| FLD-20 | 1,526 outpatient visits (1.9%) ended `expired`, the same rate as inpatient (2.0%) and emergency (2.0%) visits | 1,526 | FLD-20 + crosstab | **Q3** excludes deaths using this value; with ENC-12 and ENC-21 it points to `expired` being unreliable | contradiction (bug) | high |
| FLD-21 | Discharge disposition barely depends on visit type: home, transferred, against advice and expired are flat across types. V = 0.0475, largest gap 2.37 points, close to the line: the one real pattern is planned readmission, 6.0% after inpatient stays vs 2.9% otherwise | 138,688 | FLD-21 + crosstab | **Q3** relies on disposition for its exclusions (planned, transferred, expired); only `planned_readmission` behaves plausibly | no signal (unreliable) | high |
| FLD-22 | The visit's specialty differs from its provider's on 1,397 visits | 1,397 | FLD-22 | Q1, Q3, Q4 change by about 1% depending on which specialty is used | contradiction (bug) | medium |
| FLD-23 | The visit's specialty follows the provider's specialty on 99.0% of visits: V = 0.9887. The visit specialty is reliable apart from the 1% in FLD-22 | 138,448 | FLD-23 + summary | Q1, Q3, Q4 can use either specialty for 99% of visits | signal (good) | low |
| FLD-24 | The visit's department name differs from its specialty on 2,681 visits | 2,681 | FLD-24 | Q1 by department vs by specialty disagree on 3.3% | contradiction (bug) | low |
| FLD-25 | The visit's specialty matches its department's name on 96.7% of visits from July 2025: V = 0.9623 | 81,254 | FLD-25 + summary | none | signal (good) | low |
| FLD-26 | Of 180 visits starting within a day after a `transferred` discharge, 144 are not marked as transfer arrivals | 144 | FLD-26 + crosstab | Q3's transfer hole can't be found from the arrival side | contradiction (bug) | medium |
| FLD-27 | Arriving as a `transfer` is unrelated to the previous visit ending `transferred`: 8.1% vs 8.2% (20.0% vs 20.7% within a day). V = 0.0003 | 98,090 | FLD-27 + crosstab | **Q3:** transfers can't be stitched into one continuous stay using these fields; the transfer hole can only be sized, not repaired | no signal (unreliable) | medium |

## diagnoses

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-28 | Once the dot is restored, each code has exactly one description | 0 | FLD-28 | none | signal (good) | low |
| FLD-29 | Clean code and description agree perfectly: V = 1.0000. A positive control: the code is a consistent label for its condition | 253,512 | FLD-29 | **Q2** can label conditions by clean code or by description | signal (good) | low |
| FLD-30 | 5,142 delivery (O80) diagnoses are on patients coded male | 5,142 | FLD-30 | Q2 shows impossible combinations as if real | contradiction (bug) | low |
| FLD-31 | 5,548 female breast cancer (C50.911) diagnoses are on patients coded male | 5,548 | FLD-31 | as FLD-30 | contradiction (bug) | low |
| FLD-32 | **The codes themselves ignore sex, not just the sex column.** Using first names as independent evidence: delivery (O80) lands on patients with men's names 42.9% of the time, female breast cancer 43.5%, every other code 43.5%. V = 0.0013, largest gap 0.20 points. So FLD-30/31 are not only a sex-column problem: the likely faulty field is the code's link to the patient | 226,312 | FLD-32 + crosstab | **Q2:** a condition's pairs are counted correctly, but its patients are not the patients the condition implies | no signal (unreliable) | medium |
| FLD-33 | 5,890 delivery (O80) diagnoses are on patients under 10 or over 60 | 5,890 | FLD-33 | as FLD-30 | contradiction (bug) | low |
| FLD-34 | The newborn code Z38.00 is on a patient over 1 year old in 12,631 of 12,695 cases | 12,631 | FLD-34 | as FLD-30 | contradiction (bug) | low |
| FLD-35 | Codes ignore age: Z38.00 (newborn) is on a patient under 1 in 0.5% of cases and O80 (delivery) in 0.6%, the same as every other code (0.5%); the age spread is identical for all three. V = 0.0027, largest gap 0.58 points. Birth dates are mostly plausible (only 4% contradict registration, FLD-05), so the code is the likely problem | 253,332 | FLD-35 + crosstab | as FLD-32 | no signal (unreliable) | medium |
| FLD-36 | Codes barely depend on visit type: 19 of the 20 conditions are 20.2–21.8% inpatient, appendicitis and femur fracture included. The rule says "signal" (largest gap 4.58 points, V = 0.0202) only because of breast cancer (C50.911), 25.9% inpatient, which ties in with chemotherapy (96413, PRC profile) | 253,512 | FLD-36 + crosstab | **Q2:** apart from breast cancer + chemotherapy, conditions carry no information about the kind of care | no signal (unreliable), except C50.911 | medium |
| FLD-37 | 1,515 visits don't have exactly one primary diagnosis (all have more than one; 362 after removing copies) | 1,515 | FLD-37 | Q2 if it uses primary diagnoses only | contradiction (bug) | medium |
| FLD-38 | 314 diagnoses are dated outside their visit; all on visits with reversed dates (ENC-10) | 314 | FLD-38 | none on Q2 (pairing is by visit) | contradiction (bug, in encounters) | low |

## procedures

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-39 | Procedures barely depend on visit type: every code is 20.4–22.3% inpatient except chemotherapy (96413), 28.6%. The rule says "signal" (largest gap 6.93 points, V = 0.0354) only because of chemotherapy; hip replacements and emergency intubations are as often outpatient as blood draws | 126,377 | FLD-39 + PRC profile | Q2: procedures say almost nothing about the kind of care | no signal (unreliable), except 96413 | medium |
| FLD-40 | 3,390 obstetric delivery care (59400) procedures are on patients coded male | 3,390 | FLD-40 | Q2 shows impossible combinations as if real | contradiction (bug) | low |
| FLD-41 | The procedure itself ignores sex: against first names, 59400 lands on men's names 43.2% of the time, exactly the same as every other procedure (43.2%). V = 0.0000 | 112,750 | FLD-41 + crosstab | as FLD-40; the likely faulty field is the procedure's link to the patient, not only the sex column | no signal (unreliable) | medium |
| FLD-42 | On visits with a known provider, the performing provider is always the visit's provider | 0 | FLD-42 | none | signal (good) | low |
| FLD-43 | Visit provider and performing provider agree perfectly where the visit provider is known: V = 1.0000. A positive control | 126,169 | FLD-43 | none; supports using the performer to attribute the 144 unknown-provider visits (PRC-08) | signal (good) | low |
| FLD-44 | 7,481 of 8,278 appendectomies (90.4%) are on visits with no appendicitis diagnosis; only 9.6% carry one | 7,481 | FLD-44 + detail | **Q2:** the expected pair "appendicitis + appendectomy" is no more common than chance (lift 1.052) | contradiction (bug) | medium |
| FLD-45 | 7,661 of 8,434 obstetric delivery procedures (90.8%) are on visits with no delivery diagnosis; only 9.2% carry one | 7,661 | FLD-45 + detail | as FLD-44 (lift 1.007) | contradiction (bug) | medium |
| FLD-46 | Conditions and procedures are independent of each other on the same visit, except one pair: breast cancer + chemotherapy, lift 1.729. Every other clinically expected pair is at chance level: appendicitis + appendectomy 1.052, stroke + ECG 1.048, femur fracture + hip replacement 1.015, delivery + obstetric care 1.007, pneumonia + chest X-ray 1.005, depression + psychotherapy 0.977. The rule says "signal" (largest gap 6.06 points, V = 0.0171) only because of that one pair | 235,126 | FLD-46 + detail; `diagnosis_procedure_pairs.csv` | **Q2:** the honest answer is that, in this extract, only one condition-treatment combination is real; every other "common combination" is what random pairing produces | no signal (unreliable), except C50.911 + 96413 | high |

## billing

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-47 | Charges follow visit type strongly: V = 0.8192. Outpatient bills are all under 500, inpatient bills 60.1% at 5,000 or more. A positive control: the charge amounts are real | 136,160 | FLD-47 + crosstab | **Q4:** charged amounts can be trusted as amounts | signal (good) | low |
| FLD-48 | Payment status contradicts the amounts on 81,685 bills (60%) | 81,685 | FLD-48 | **Q4** if revenue is read from status | contradiction (bug) | high |
| FLD-49 | Status says nothing about the money: every status has about 17% paid nothing, 50% part, 33% in full, within 1 point of the overall mix. V = 0.0509 just clears the line only because overpayments cluster in one group (private-insurance bills marked "partially paid", 6.6% overpaid) | 136,160 | FLD-49 + crosstab | **Q4:** "collected" must come from `paid_amount`; status can't be used | no signal (unreliable), except that cluster | high |
| FLD-50 | Payer type says nothing about status: self-pay bills are outstanding or written off as often as insured ones. V = 0.0124, largest gap 1.85 points | 136,160 | FLD-50 + crosstab | Q4 by payer can report amounts, not collection status | no signal (unreliable) | low |
| FLD-51 | Every bill is dated on its visit's admission date | 0 | FLD-51 | none; bill month = visit month for Q4 | signal (good) | low |
| FLD-52 | 141 charges are negative: flipped signs, not refunds (BIL-04) | 141 | FLD-52 | **Q4:** each subtracts a normal bill | contradiction (bug) | medium |
| FLD-53 | Payer type barely affects what is paid: every payer has 15.8–17.2% paid nothing and 31.6–33.1% in full. V = 0.0574 clears the line only through the same private-insurance overpayment cluster as FLD-49 | 136,160 | FLD-53 + crosstab | Q4 collection rate by payer shows no real difference | no signal (unreliable), except that cluster | low |
| FLD-54 | Specialty doesn't move the charge: within each visit type, every specialty has about the same median (outpatient 216–224, emergency 1,312–1,371, inpatient 6,280–6,584). One exception: Oncology inpatient stays are cheaper, median 4,702. V = 0.0177, largest gap 2.84 points | 136,160 | FLD-54 + crosstab | **Q4:** revenue by specialty is driven by how many visits of each type a specialty has, not by what it charges (except Oncology inpatient) | no signal (unreliable), except Oncology inpatient | medium |
