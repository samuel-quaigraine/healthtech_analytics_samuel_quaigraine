# Findings: field reliability

Verdicts: **signal (good)** = the two fields are related as they should be; **contradiction (bug)** = two fields
that should agree don't; **no signal (unreliable)** = two fields that should be related are independent in this
extract (Cramér's V below 0.05 and every group within 3 percentage points of the overall share), so at least one
of them carries no information. "Independent in this extract" is what the numbers show; it does not prove the
values were generated at random.

Risk follows the four questions: a column that no Q1–Q4 answer depends on is **low risk even if it is completely
unreliable**.

## patients

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-01 | Sex carries no information: after ISO 5218 mapping, the share of men's first names is 43.0–45.3% under every code (M, F and Unknown alike). V = 0.0049, largest gap 0.40 points | 36,254 | FLD-01 + crosstab | none of Q1–Q4 uses sex; makes every sex-based plausibility check (DIA-12, DIA-13, PRC-10) inconclusive | no signal (unreliable) | low |
| FLD-02 | No single raw spelling carries the signal either: '1', 'M', 'Male', 'F', '2'… all sit at 42.2–45.3% men's names. V = 0.0185, largest gap 1.71 points | 36,254 | FLD-02 + crosstab | as FLD-01 | no signal (unreliable) | low |
| FLD-03 | City and region disagree for 36,452 patients (90%) | 36,452 | FLD-03 | none of Q1–Q4 uses geography | contradiction (bug) | low |
| FLD-04 | Region is independent of city: each city's patients are spread over all 10 regions, 8.7–10.8% in each; the correct region gets 9.4–10.6%. V = 0.0157, largest gap 1.03 points. Region is the likely noise (city has 7 plausible values; region shows no pattern at all) | 40,520 | FLD-04 + crosstab | none of Q1–Q4 uses geography | no signal (unreliable) | low |
| FLD-05 | 1,645 patients are born after their registration date (4%) | 1,645 | FLD-05 | none of Q1–Q4 uses age | contradiction (bug) | low |
| FLD-06 | 10,716 Paediatrics visits are by patients aged 18 or over: 81% of all Paediatrics visits | 10,716 | FLD-06 + crosstab | Q1, Q3, Q4 group by specialty: "Paediatrics" doesn't mean "children" in this extract | contradiction (bug) | medium |
| FLD-07 | Paediatrics visits are no more often children than any other visit: 19.2% under 18 vs 18.4% for other specialties. V = 0.0058, largest gap 0.69 points. Either the visit specialty or the birth date ignores the patient; diagnosis codes also ignore age (DIA-14, DIA-15), so the clinical fields look assigned without regard to the patient | 138,593 | FLD-07 + crosstab | as FLD-06; can't say which field is wrong | no signal (unreliable) | medium |

The full per-column verdicts are in `column_reliability.md`; the proposed fixes in `cleaning_rules.md`.

## providers

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| FLD-08 | Every provider's specialty matches their current department's name | 0 | FLD-08 | none | signal (good) | low |
| FLD-09 | Provider specialty and current department name agree perfectly: V = 1.0000. A positive control: the test does detect a real link when there is one, which makes the "no signal" verdicts more credible | 318 | FLD-09 | none | signal (good) | low |
| FLD-10 | All 12 inactive providers have visits in the last 30 days of data | 12 | FLD-10 | Q1, Q3, Q4 if anyone filters on `active` | contradiction (bug) | medium |
| FLD-11 | The active flag says nothing about activity: every one of the 318 providers has visits in the last 30 days (so V can't be computed); inactive providers average 15.1 such visits, active ones 17.8 | 318 | FLD-11 + crosstab | as FLD-10 | no signal (unreliable) | medium |
| FLD-12 | No visit is dated before its provider's hire date; hire dates are consistent with activity | 0 | FLD-12 | none | signal (good) | low |
| FLD-13 | No provider is titled anything other than "Dr.": no nurses or physician assistants (the expectation comes from my_summary.md, not the brief) | 0 | FLD-13 | Q1 counts doctor-led visits only, if other staff exist | unclear | low |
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
| FLD-30 | Delivery (O80) is recorded on 5,142 patients coded male | 5,142 | FLD-30 | Q2 shows impossible combinations as if real | contradiction (bug) | low |
| FLD-31 | Female breast cancer (C50.911) is recorded on 5,548 patients coded male | 5,548 | FLD-31 | as FLD-30 | contradiction (bug) | low |
| FLD-32 | **The codes themselves ignore sex, not just the sex column.** Using first names as independent evidence: delivery (O80) lands on patients with men's names 42.9% of the time, female breast cancer 43.5%, every other code 43.5%. V = 0.0013, largest gap 0.20 points. So FLD-30/31 are not only a sex-column problem: the likely faulty field is the code's link to the patient | 226,312 | FLD-32 + crosstab | **Q2:** a condition's pairs are counted correctly, but its patients are not the patients the condition implies | no signal (unreliable) | medium |
| FLD-33 | Delivery (O80) is recorded on 5,890 patients under 10 or over 60 | 5,890 | FLD-33 | as FLD-30 | contradiction (bug) | low |
| FLD-34 | The newborn code Z38.00 is on a patient over 1 year old in 12,631 of 12,695 cases | 12,631 | FLD-34 | as FLD-30 | contradiction (bug) | low |
| FLD-35 | Codes ignore age: Z38.00 (newborn) is on a patient under 1 in 0.5% of cases and O80 (delivery) in 0.6%, the same as every other code (0.5%); the age spread is identical for all three. V = 0.0027, largest gap 0.58 points. Birth dates are mostly plausible (only 4% contradict registration, FLD-05), so the code is the likely problem | 253,332 | FLD-35 + crosstab | as FLD-32 | no signal (unreliable) | medium |
| FLD-36 | Codes barely depend on visit type: 19 of the 20 conditions are 20.2–21.8% inpatient, appendicitis and femur fracture included. The rule says "signal" (largest gap 4.58 points, V = 0.0202) only because of breast cancer (C50.911), 25.9% inpatient, which ties in with chemotherapy (96413, PRC profile) | 253,512 | FLD-36 + crosstab | **Q2:** apart from breast cancer + chemotherapy, conditions carry no information about the kind of care | no signal (unreliable), except C50.911 | medium |
| FLD-37 | 1,515 visits don't have exactly one primary diagnosis (all have more than one; 362 after removing copies) | 1,515 | FLD-37 | Q2 if it uses primary diagnoses only | contradiction (bug) | medium |
| FLD-38 | 314 diagnoses are dated outside their visit; all on visits with reversed dates (ENC-10) | 314 | FLD-38 | none on Q2 (pairing is by visit) | contradiction (bug, in encounters) | low |
