# Findings: providers

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| PRO-01 | Two pairs of providers share name, specialty and department: Esi Bediako (3065, 3315) and Kwesi Larbi (3077, 3111). Each pair has different NPIs and hire dates, and both IDs in a pair see about 440–480 patients over the same two years | 4 | PRO-01 + detail | If they were one person, per-provider counts would be split; specialty and department totals are unaffected either way | unclear (leans: different people) | low |
| PRO-02 | 108 providers share a name with someone but differ in specialty or department | 108 | PRO-02 | none, as long as nobody merges providers on name | real edge case | low |
| PRO-03 | The NPI fails the official check digit on 290 of 318 providers: the numbers are synthetic | 290 | PRO-03 | none on Q1–Q4; NPI can't be used to identify or de-duplicate providers | real edge case (synthetic extract) | low |
| PRO-04 | No NPI is used twice | 0 | PRO-04 | none | clean | low |
| PRO-05 | Every NPI is present and exactly 10 digits | 0 | PRO-05 | none | clean | low |
| PRO-06 | 12 providers are marked inactive | 12 | PRO-06 | Q1, Q3, Q4 if a report filters on `active` | real edge case | low |
| PRO-07 | All 12 inactive providers have encounters in the last 30 days of data (9 to 20 visits each) | 12 | PRO-07 + detail | Q1, Q3, Q4: filtering on `active` would drop real, recent visits | real edge case | medium |
| PRO-08 | Every provider has a valid specialty | 0 | PRO-08 | none | clean | low |
| PRO-09 | Every provider has a valid current department | 0 | PRO-09 | none | clean | low |
| PRO-10 | Every provider's specialty matches their current department's name | 0 | PRO-10 | none | clean | low |
| PRO-11 | Every provider is titled "Dr.": no nurses or physician assistants. The expectation that they'd be included comes from `my_summary.md`, not from the official brief | 318 | PRO-11 | Q1 counts doctor-led visits only, if other staff exist; may relate to the 240 encounters with unknown provider IDs 9001–9995 (see encounters) | unclear | low |
| PRO-12 | No encounter is dated before its provider's hire date | 0 | PRO-12 | none | clean | low |
| PRO-13 | No hire date is missing or after the end of the data | 0 | PRO-13 | none | clean | low |
| PRO-14 | Every provider has at least one encounter | 0 | PRO-14 | none | clean | low |
| PRO-15 | No name has extra spaces or is written in all capitals or all lower case | 0 | PRO-15 | none | clean | low |
| PRO-16 | The active flag carries no information about activity: all 318 providers, active or not, have visits in the last 30 days (inactive average 15.1 visits, active 17.8) (see FLD-10, FLD-11) | 318 | FLD-10, FLD-11 | Q1, Q3, Q4 if anyone filters on `active` | no signal (unreliable) | medium |
| PRO-17 | From 2025-07-01, visits are recorded in the provider's current department 95.5% of the time; the other 3,649 visits belong to 29 providers. The department on the visit is reliable and shows real moves (see FLD-14, FLD-15) | 3,649 | FLD-14, FLD-15 | provider history from July 2025 is recoverable | signal (good) | low |

The table's main limit is not a defect in its rows: `department_id` holds only the current department, so it
can't say where a provider worked in the past. That is the provider history topic (`findings/provider_history/`).

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Two doctors with the same name | Different specialty or department, unique NPI | PRO-02: 108 rows; PRO-04: 0 |
| Inactive providers still seeing patients | `active` is today's status, not a leaving date | PRO-07: all 12, up to 2026-08-31 |
| NPIs that fail the check digit | The extract uses made-up numbers; they're still unique | PRO-03: 290; PRO-04: 0 |
