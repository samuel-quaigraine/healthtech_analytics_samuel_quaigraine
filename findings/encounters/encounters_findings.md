# Findings: encounters

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| ENC-01 | 95 visits belong to 92 patient IDs that aren't in `patients`, all in 999000–999996 | 95 | ENC-01 + detail | Q1 distinct patients; Q3 can't link these visits to a person | unclear (likely test records) | low |
| ENC-02 | 240 visits belong to 218 provider IDs that aren't in `providers`, all in 9001–9995 | 240 | ENC-02 + detail | Q1, Q3, Q4 if specialty is taken from the provider; none if taken from the visit | unclear (staff missing from the extract, or bad IDs) | medium |
| ENC-03 | Department is blank on all 57,434 visits before 2025-07-01, as documented for the system upgrade | 57,434 | ENC-03 + profile | Q1 can't report by department before July 2025; provider history before then can't be recovered | real edge case | medium |
| ENC-04 | No visit from 2025-07-01 onwards is missing its department | 0 | ENC-04 | none | clean | low |
| ENC-05 | Every filled department ID exists in `departments` | 0 | ENC-05 | none | clean | low |
| ENC-06 | Every visit has a valid specialty ID | 0 | ENC-06 | none | clean | low |
| ENC-07 | 565 visits were never closed (no discharge date); 253 of them were admitted in Aug 2026 | 565 | ENC-07 + detail | Q3: an open visit can't start the 30-day clock | real edge case (the 253 recent ones) | medium |
| ENC-08 | 312 open visits were admitted before Aug 2026: never closed | 312 | ENC-08 + detail | Q3 loses these as index visits | bug | medium |
| ENC-09 | All 565 open visits already have a discharge disposition (439 `home`, 11 `expired`) | 565 | ENC-09 + detail | Q3 uses disposition to exclude deaths, transfers and planned returns; on open visits it can't be true | bug | medium |
| ENC-10 | 180 visits are discharged 1 to 4 days before they were admitted | 180 | ENC-10 + detail | Q3: negative gaps between visits; length of stay distorted | bug | high |
| ENC-11 | 262 visits are copies (same patient, provider, admission date and visit type); 261 of the copies are in the 1135001+ block. Update from relationships: those 261 are all empty visits (REL-05); the remaining one has its own diagnoses and bill and a different discharge, so it is a second real visit, not a copy (REL-13). True copies: 261 | 262 | ENC-11 + detail; REL-05, REL-13 | **Q3:** each copy looks like a same-day readmission. **Q1:** double-counted visits | bug | high |
| ENC-12 | 9,400 visits are admitted after the patient's recorded death, for 1,812 patients, up to 721 days later (median 221) | 9,400 | ENC-12 + detail | **Q3:** these count as readmissions. **Q1:** inflated workload. Which field is wrong is unclear: see ENC-21 | bug | high |
| ENC-13 | 139 visits are admitted before the patient was born | 139 | ENC-13 | none directly; more likely a wrong birth date (PAT-07 to PAT-09) than a wrong visit | bug | low |
| ENC-14 | 1,439 visits start before the same patient's previous visit ended (1,543 against any earlier visit) | 1,439 | ENC-14 + detail | Q3: 0-day or negative gaps; some may be transfers | unclear | medium |
| ENC-15 | 102 outpatient visits are not same-day. All 102 are discharged before they were admitted, so all are ENC-10 visits; no outpatient visit ends on a later day | 102 | ENC-15 + ENC-10 | none beyond ENC-10 | bug (part of ENC-10) | low |
| ENC-16 | The visit's specialty differs from its provider's specialty on 1,397 visits | 1,397 | ENC-16 + detail | Q1, Q3, Q4 change by about 1% depending on which specialty is used | unclear | medium |
| ENC-17 | The visit's department name differs from its specialty name on 2,681 visits | 2,681 | ENC-17 + detail | Q1 by department vs by specialty disagree; feeds provider history | unclear | medium |
| ENC-18 | 39 encounter IDs are missing, scattered between 1136305 and 1138707 (all inside the 1135001+ block); nothing references them | 39 | ENC-18 + detail | none | real edge case | low |
| ENC-19 | Visit type, admission source and disposition are always filled and always one of the known values | 0 | ENC-19 | none | clean | low |
| ENC-20 | 3,688 visits sit in the 1135001+ ID block, which holds 261 of the 262 duplicate copies (and the empty visits, see relationships) | 3,688 | ENC-20 + ENC-11 detail | Q1, Q3 through ENC-11 and the empty visits | unclear | medium |
| ENC-21 | 153 patients have two to four visits ending `expired` (134 twice, 16 three times, 3 four times) | 153 | ENC-21 | Q3: the death exclusion rests on a value that is sometimes impossible; makes ENC-12 more likely a wrong `expired` than wrong later visits | bug | high |
| ENC-22 | Emergency and inpatient stays are indistinguishable (average 2.90 vs 2.87 days, same spread); only outpatient is a distinct kind of visit (see FLD-16, FLD-17) | 57,369 | FLD-16, FLD-17 | Q1: the emergency/inpatient split is a label, not a different kind of stay; Q3 if index visits are inpatient only | no signal (unreliable) | medium |
| ENC-23 | Admission source barely depends on visit type: 11.7% of outpatients arrive by ambulance, as many as emergencies (see FLD-18, FLD-19) | 9,476 | FLD-18, FLD-19 | none directly | no signal (unreliable) | low |
| ENC-24 | Discharge disposition barely depends on visit type: 1,526 outpatient visits end `expired`, the same 2% rate as inpatient stays; only planned readmission is higher after inpatient stays (see FLD-20, FLD-21) | 1,526 | FLD-20, FLD-21 | Q3: the death and transfer exclusions rest on an unreliable value | no signal (unreliable) | high |
| ENC-25 | Arriving as a transfer is unrelated to the previous visit ending transferred (8.1% vs 8.2%); 144 of 180 visits right after a transfer are not marked as transfers (see FLD-26, FLD-27) | 144 | FLD-26, FLD-27 | Q3: transfers can be counted, not stitched into continuous stays | no signal (unreliable) | medium |
| ENC-26 | The visit specialty is reliable: it matches the provider's specialty on 99.0% of visits and the department name on 96.7% (see FLD-22 to FLD-25) | 138,448 | FLD-23, FLD-25 | Q1, Q3, Q4: revised in Phase 5: the agreement holds because both are the current specialty; past visits of movers are mislabelled (PHX-13), so report under the recommended rule (SPA-10) | signal (good), revised | medium |

Risk ranking: the four high-risk findings (ENC-10, ENC-11, ENC-12, ENC-21) all hit Q3, the readmission rate the
penalty depends on. ENC-12 and ENC-21 together suggest the `expired` disposition is the unreliable field: 72% of
the patients with an `expired` visit (1,812 of 2,515) are seen again. How each hole changes the readmission rate is
the readmission topic.

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Blank department on older visits | The column arrived with the July 2025 upgrade (schema comment) | ENC-03: 57,434, all before 2025-07-01; ENC-04: 0 |
| Open visits in the last month | Patients still admitted when the extract was taken | 253 of 565 admitted in Aug 2026 |
| Gaps in the encounter ID sequence | 39 IDs missing; nothing in the extract references them | ENC-18 |
| Planned readmissions | A real disposition: exclude from unplanned rates, don't delete | 4,961 in the profile |
