# Findings: specialty attribution

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| SPA-01 | The visit specialty differs from the provider's specialty on 1,397 visits (1%) | 1,397 | SPA-01 + by month | Q1, Q3, Q4 shift by about 1% depending on the source | bug (noise) | medium |
| SPA-02 | The disagreement is spread over 314 of 318 providers | 314 | SPA-02 + per provider | no single provider to fix | real edge case | low |
| SPA-03 | No provider has more than 11 such visits | 11 | SPA-03 | as SPA-02 | real edge case | low |
| SPA-04 | No month has more than twice the average rate (0.68–1.26% every month); hospitals 0.89–0.99% | 0 | SPA-04 + by month, by hospital | no time or place cluster | clean | low |
| SPA-05 | The visit specialty differs from the department's name on 2,681 visits from July 2025 | 2,681 | SPA-05 | Q1 by department and by specialty disagree on 3.3% | bug | high |
| SPA-06 | 1,896 of them carry the provider's current specialty in an old department of another specialty: overwritten history (PHX-13); 26.6% of movers' visits vs 1.0% for others | 1,896 | SPA-06 + movers split | **Q1, Q3, Q4:** past visits counted under a specialty not practised at the time | bug | high |
| SPA-07 | 758 have department and provider agreeing while the visit specialty differs: noise in the visit specialty | 758 | SPA-07 | about 1% of visits mislabelled | bug (noise) | medium |
| SPA-08 | 27 match neither explanation (all three differ, or unknown provider) | 27 | SPA-08 | negligible | unclear | low |
| SPA-09 | 240 visits by unknown providers have only the visit specialty | 240 | SPA-09 | the visit specialty must stay as the fallback | real edge case | low |
| SPA-10 | The recommended rule (department's specialty from July 2025, else the provider's specialty at the time, else the visit specialty) changes 6,088 visits (4.4%); Neurology +918 (+10%), Pulmonology −620, General Surgery +430, General Medicine −425 | 6,088 | SPA-10 + impact table | **Q1, Q3, Q4:** per-specialty numbers move by up to 10% depending on the source | real edge case (decision) | high |

**Recommendation:** report each visit under the department's specialty from July 2025, and under the provider's
specialty at the time (Type 2) before that; use the visit's own `specialty_id` only for unknown providers. The
visit specialty is the provider's current specialty copied onto past visits, so it fails the compliance requirement.
Adopted in ADR 0001 (the specialty on the fact) and ADR 0004 (the specialty at the time). The column register (`findings/field_reliability/column_reliability.md`) and cleaning
rule R-17 are updated accordingly.
