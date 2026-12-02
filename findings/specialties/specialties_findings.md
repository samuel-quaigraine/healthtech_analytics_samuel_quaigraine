# Findings: specialties

No defects. All six checks in `specialties_checks.sql` return 0 rows.

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| SPE-01 | No specialty name is missing or blank | 0 | SPE-01 | none | clean | low |
| SPE-02 | No specialty name is duplicated, even ignoring case and spaces | 0 | SPE-02 | none | clean | low |
| SPE-03 | No name has extra spaces or is written in all capitals or all lower case | 0 | SPE-03 | none | clean | low |
| SPE-04 | Every specialty has a department of the same name in at least one hospital | 0 | SPE-04 | none | clean | low |
| SPE-05 | Every specialty has at least one provider | 0 | SPE-05 | none | clean | low |
| SPE-06 | Every specialty is used on encounters | 0 | SPE-06 | none | clean | low |

`specialties` can be used as the specialty dimension as it is. Whether a report should take an encounter's
specialty from `encounters.specialty_id` or from the provider is a separate question (see
`findings/specialty_attribution/`).

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Oncology, Neurology and Psychiatry have only 2 departments, the others 3 | Tema General Hospital has no such service. A real gap, not missing data | SPE-04 detail; see departments |
