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
