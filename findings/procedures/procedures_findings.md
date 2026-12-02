# Findings: procedures

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| PRC-01 | Each CPT code has exactly one description and vice versa | 0 | PRC-01 | none | clean | low |
| PRC-02 | No row is an exact copy of another | 0 | PRC-02 | none | clean | low |
| PRC-03 | No code is repeated on the same visit | 0 | PRC-03 | none | clean | low |
| PRC-04 | Every procedure belongs to an existing visit | 0 | PRC-04 | none | clean | low |
| PRC-05 | Every performing provider exists in `providers` | 0 | PRC-05 | none | clean | low |
| PRC-06 | 159 procedures are dated outside their visit; all are on visits discharged before admitted (ENC-10) | 159 | PRC-06 + detail | Q2 none (pairing is by visit). The visit's dates are wrong, not the procedure date | bug (in encounters) | low |
| PRC-07 | 112 procedures are dated after the end of the data (2026-09-01 to 2026-09-21), all on visits still open, up to 25 days after admission | 112 | PRC-07 + detail | Q2 none. Either scheduled procedures recorded in advance, or the extract was taken later than its last admission date | unclear | low |
| PRC-08 | 208 procedures (0.16%) were performed by someone other than the visit's provider; all are on 144 visits whose own provider is unknown (ENC-02) | 208 | PRC-08 + detail | Q1, Q3, Q4: for 144 of the 240 unknown-provider visits, the performing provider is a known clue to who saw the patient | real edge case | low |
| PRC-09 | 54,152 visits (39%) have no procedure | 54,152 | PRC-09 | Q2 only sees visits with both a diagnosis and a procedure | real edge case | low |
| PRC-10 | Obstetric delivery (59400) is on 3,390 patients coded male (ISO 5218); 2,669 without the code '1'. 40.2% male, the same as men's share of all patients | 3,390 | PRC-10 + detail | Q2 lists impossible combinations as if real; the code ignores sex, and sex may be noise (Phase 4b) | bug (code or sex) | low |
| PRC-11 | No code, description, date or provider is missing | 0 | PRC-11 | none | clean | low |
| PRC-12 | Every CPT code is 5 digits | 0 | PRC-12 | none | clean | low |

Risk ranking: no high-risk findings. Procedures are the cleanest clinical table. The two oddities that matter later
are clinical plausibility (procedures barely depend on visit type or patient sex, see Phase 4b) and the clue in
PRC-08 for attributing the unknown-provider visits.

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Visits with no procedure | Many consultations need none | PRC-09: 54,152 |
| Procedures dated outside their visit | The visit's own dates are reversed | PRC-06: all 159 on ENC-10 visits |
| A different provider performing the procedure | Only happens where the visit's provider is unknown; the performer is a real provider | PRC-08: all 208 on ENC-02 visits |
