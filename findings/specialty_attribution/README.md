# Specialty attribution: which specialty does a visit belong to?

Q1 (workload), Q3 (readmissions) and Q4 (revenue) all report **by specialty**, so every visit needs one. The
extract offers three sources, and they disagree. Every number comes from `specialty_attribution_checks.sql`
(SPA-xx).

| Source | What it really holds | Coverage |
| --- | --- | --- |
| `encounters.specialty_id` (visit specialty) | a copy written by the front end: the provider's **current** specialty, plus about 1% noise | every visit |
| the provider's specialty (`providers.specialty_id`) | the provider's **current** specialty only | known providers (all but 240 visits) |
| the department's name (`encounters.department_id`) | where the visit **took place**, at the time; department names are specialty names | from 2025-07-01 only (58.6%) |

## Disagreement 1: visit specialty vs provider's specialty (1,397 visits, 1%)

- Spread over **314 of the 318 providers**, 0 to 11 visits each (SPA-01..03).
- Steady over time: 0.68–1.26% in every month; no month above twice the average (SPA-04).
- The same in every hospital: 0.89–0.99%.

**Verdict:** scattered noise in the visit specialty. No provider, period or hospital accounts for it.

## Disagreement 2: visit specialty vs department (2,681 visits from July 2025)

This one has two different causes (SPA-05..08):

| Cause | Visits | What it means |
| --- | --- | --- |
| The visit carries the provider's current specialty, but the visit happened in a department of another specialty | 1,896 | **Overwritten history.** A mover's visits in their old department are labelled with their new specialty (PHX-13) |
| Department and provider agree; the visit specialty is the odd one out | 758 | The same 1% noise as disagreement 1 |
| All three differ, or the provider is unknown | 27 | Remainder |

It clusters exactly where history was overwritten: **26.6% of the 29 movers' visits** disagree, against **1.0%**
for all other providers. By hospital it is higher at Korle Teaching (4.9%) than at Ridge Memorial (2.7%) or Tema
General (2.1%); the reason for that hospital difference was not investigated further.

## Recommendation

Report every visit under the specialty **where the provider practised at the time**:

1. **From 2025-07-01:** the department's specialty. It records where the visit took place, it agrees with the
   provider's department on 95.5% of visits (100% for providers who never moved, FLD-15), and it isn't overwritten.
2. **Before 2025-07-01:** the provider's specialty at the time, from the Type 2 provider dimension: a mover's old
   specialty before their fitted move date, otherwise the provider's specialty.
3. **Unknown providers (240 visits):** the visit's own specialty, the only source.

**Why not the visit specialty?** It looks reliable (99% agreement with the provider), but only because both hold
the *current* specialty. It mislabels 4,737 pre-move visits of the 15 movers who changed specialty (PHX-13) and
carries about 1% noise. Using it would contradict the compliance requirement that reports reflect where a provider
was at the time.

**Limits:** before July 2025 the rule rests on two assumptions: each mover moved only once (PHX-07 supports it), and
the other 289 providers didn't move before July 2025 (unverifiable, PHX-11). The ~1% noise in the visit specialty
before July 2025 is corrected by rule 2 (the provider's specialty is used instead), but that correction can't be
checked against a department.

## What the choice does to the numbers

Visits per specialty (Q1's base) under each source:

| Specialty | Visit specialty | Provider's specialty | Recommended rule | Recommended − visit |
| --- | --- | --- | --- | --- |
| Cardiology | 9,093 | 9,073 | 9,034 | −59 |
| Orthopaedics | 10,655 | 10,622 | 10,436 | −219 |
| Paediatrics | 13,275 | 13,285 | 13,628 | +353 |
| General Medicine | 16,293 | 16,308 | 15,868 | −425 |
| Obstetrics and Gynaecology | 9,762 | 9,702 | 10,098 | +336 |
| General Surgery | 7,512 | 7,456 | 7,942 | +430 |
| Emergency Medicine | 12,067 | 12,049 | 11,759 | −308 |
| Oncology | 15,536 | 15,532 | 15,213 | −323 |
| Nephrology | 12,116 | 12,109 | 12,133 | +17 |
| Pulmonology | 11,997 | 12,002 | 11,377 | −620 |
| Neurology | 9,143 | 9,087 | 10,061 | **+918** |
| Psychiatry | 11,239 | 11,223 | 11,139 | −100 |

(The provider's-specialty column excludes the 240 visits by unknown providers.)

**6,088 visits (4.4%) change specialty** under the recommended rule (SPA-10). Neurology gains 918 visits (+10%):
three providers moved out of Neurology (3051, 3018, 3155), and their earlier visits were being counted under their new specialty.
The choice is adopted in [ADR 0001](../../decisions/0001-fact-table-grain.md) and
[ADR 0004](../../decisions/0004-provider-department-history.md); this is the evidence for it.

## How to regenerate

```bash
./scripts/psql.sh findings/specialty_attribution/specialty_attribution_checks.sql > findings/output/specialty_attribution_checks.txt
```
