# Findings memo: the clinical extract diagnosed

The clinical extract diagnosed: how slow the four questions are on the schema as delivered, and every problem
found in the data, how it was found, what it does to the answers, ranked by risk. Every number cites a finding ID;
the evidence is one click away in `findings/<area>/` and `benchmarks/`.

**Sizes: 4× is the scale-up script's default; 12× is three times that default.** 4× = 554,752 encounters (the
brief's "about half a million"); 12× = 1,664,256 (the brief's "3×"). Problem counts below are at 1× (the delivered
sample, 138,688 encounters) with a rate per 1,000 rows; the rates are identical at 4× and 12× (SCL-10). The larger
sizes add volume, not variety: they are copies of the sample (SCL-11).

## 1. Summary

- **No question answers within the 2-second budget on the schema as delivered.** At 4× they take 3.5 to 7.6 seconds;
  at 12×, 12.4 to 72.3 seconds. The slowest is Q2 (conditions and treatments): 7.6 s at 4×, 72.3 s at 12×.
- **Adding indexes doesn't fix it.** On a copy with six indexes, PostgreSQL used none of them for the four questions,
  forcing them made three of four runs slower, and every write became 1.8 to 2.4 times slower
  (`experiments/indexing/README.md`).
- **The data is worse than "fine".** The top risks:
  - the specialty on each visit is today's specialty written onto past visits (PHX-13);
  - the "expired" outcome that readmissions rely on is unreliable (ENC-24);
  - conditions and treatments are paired no more often than chance, except one pair (FLD-46);
  - payment status contradicts the money on 60% of bills (BIL-10);
  - 2,806 visits are empty (REL-03);
  - 424 patients are stored twice (PAT-01).
- **Readmissions:** read literally (next visit within 30 days), 24.2% of closed visits and 30.0% of inpatient stays
  are readmitted (RDM-01, RDM-02). With every hole closed, the inpatient rate is 21.60%, or 20.35% if recorded
  deaths are trusted (RDM-19); ADR 0006 makes 21.60% the headline.
- **Oncology** looks worst on the literal inpatient rate (39.4%) because of planned chemotherapy returns. With every
  hole closed it is 19.9%, in line with every other specialty (19.4–21.2%).
- **Compliance:** where providers worked is recoverable from July 2025 (58.5% of visits, high confidence). For the
  29 providers who moved, it is partly recoverable before July 2025 (5,307 visits, 3.8%, medium confidence). For
  everyone else before July 2025 it is lost (37.5% of visits, low confidence: PHX-11).

## 2. Baseline timings

Warm median of 5 runs (cold run in brackets), the four questions against `clinical` as delivered. Plans and method:
[`benchmarks/results.md`](../benchmarks/results.md), [`benchmarks/results/baseline/`](../benchmarks/results/baseline/).

| Question | 4× (554,752 encounters) | 12× (1,664,256 encounters) | Within 2 s? |
| --- | --- | --- | --- |
| Q1 Specialty workload | 3.5 s (3.2 s) | 16.6 s (11.6 s) | no |
| Q2 Conditions and treatments | 7.6 s (11.6 s) | **72.3 s** (73.7 s) | no |
| Q3 Readmissions | 4.2 s (2.4 s) | 17.4 s (18.7 s) | no |
| Q4 Revenue | 4.3 s (2.1 s) | 12.4 s (10.3 s) | no |

Why, from the plans:
- Every table is read in full.
- Sorts and hash tables overflow the default 4 MB of working memory and spill to disk (about 900 MB of temporary
  files for Q2 at 12×).
- Q3's self-join builds every pair of a patient's visits and discards 4.56 million at 12× (`Rows Removed by Join
  Filter: 4556088`, `benchmarks/results.md`).

With indexes on a copy, the same questions took 15.3 / 46.1 / 14.9 / 12.7 s at 12×, with the same plans (no index
used).

**The as-is answers** are saved in [`baseline/results/`](../baseline/results/) and summarised, with their caveats,
in [`baseline/README.md`](../baseline/README.md). At 4×:
- Read as "any later visit within 30 days" (the baseline query), 25.0% of all discharges are readmissions.
- Oncology is highest at 27.9% of all discharges, because of planned chemotherapy returns. Specialty there comes
  from the department where recorded.
- 1,058.6 million was charged and 734.5 million collected (69.4%).
- The top condition-treatment pair is breast cancer + chemotherapy, the only one above chance.

## 3. Ranked findings

Risk = how badly the problem would mislead Q1–Q4 or the compliance requirement; readmission (Q3) weighs most
because of the penalty. Verdicts, as in the findings files: **bug** (wrong data), **real edge case** (real
data that reports must handle, including information the extract doesn't hold), **unclear** (could be real; report,
don't delete), **clean** (nothing found). Detection methods: *check* = a read-only SQL count; *crosstab* = two
fields compared in a table, with Cramér's V (0 = unrelated, 1 = fully linked).

| Rank | ID(s) | Problem | How detected | Rows (1×) · per 1,000 | Impact on Q1–Q4 | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | PHX-13, SPA-05, SPA-06, SPA-10, ENC-16, ENC-17, ENC-26, SPA-01..03, SPA-07, SPA-08, FLD-22, FLD-24 | **The visit's specialty is the provider's current specialty written onto past visits** (plus about 1% noise, spread over 314 of 318 providers, at most 11 visits each; 27 visits match no explanation). 15 providers changed specialty when they moved; 97.6–99.7% of their pre-move visits carry the new one | checks PHX-13, SPA-05..07: visit specialty compared with the department where the visit took place and with the move date fitted per provider | 4,737 mislabelled · 34.2 per 1,000 visits; the recommended source changes 6,088 · 43.9 | **Q1, Q3, Q4** grouped by a specialty not practised at the time; Neurology undercounted by 918 visits (10%). Fails the "where they were at the time" requirement | bug |
| 2 | ENC-24, FLD-20, FLD-21, ENC-12, ENC-21, RDM-05, RDM-06, ENC-09 | **The discharge outcome is unreliable, above all "expired".** 9,400 visits happen after a recorded death; 153 patients "die" 2 to 4 times; outpatients "die" as often as inpatients (1.9% vs 2.0%) | checks ENC-12, ENC-21, FLD-20; crosstab FLD-21 (visit type × outcome, V = 0.0475) | 9,400 visits after death · 67.8 per 1,000 visits; 4,508 counted as readmissions · 32.5 | **Q3:** the death and transfer exclusions rest on this value; impossible returns count as readmissions. **Q1:** inflated workload | bug |
| 3 | FLD-46, PRC-14, FLD-44, FLD-45, FLD-36, FLD-39, DIA-20 | **Conditions and treatments are independent except one pair.** Only breast cancer + chemotherapy beats chance (lift 1.73); appendicitis + appendectomy, delivery + obstetric care, fracture + hip replacement are all at chance (lift 0.98–1.05); 90% of appendectomies have no appendicitis on the visit | crosstab FLD-46 (V = 0.0171); lift per pair (`diagnosis_procedure_pairs.csv`); checks FLD-44, FLD-45 | 7,481 appendectomies without appendicitis · 59.2 per 1,000 procedures | **Q2:** every "common combination" except one is what random pairing produces; the honest answer has a single real pattern | unclear (looks synthetic) |
| 4 | BIL-10, BIL-06..09, BIL-16, FLD-48, FLD-49, FLD-50, FLD-53 | **Payment status contradicts the money on 60% of bills**, and says nothing about it: every status has about 17% paid nothing, 50% part, 33% in full; payer type says nothing about either (FLD-50, FLD-53) | checks BIL-06..10; crosstab FLD-49 (status × amount paid) | 81,685 · 597.9 per 1,000 bills | **Q4:** revenue must come from the amounts (charged, `paid_amount`), never from the status | bug |
| 5 | REL-03, REL-05, REL-06, DIA-11, BIL-12, RDM-18 | **2,806 visits are empty**: no diagnosis, procedure or bill; 261 are duplicate copies, 2,545 unexplained; spread over all 24 months (not late data) | checks REL-03..07 (anti-joins: visits with no matching child rows) | 2,806 · 20.2 per 1,000 visits | **Q1:** inflate workload by 2%. **Q3:** 2,696 readmissions return to an empty visit | unclear |
| 6 | PAT-01, PAT-14, RDM-16 | **424 patients are stored twice** under new IDs (a second import, IDs 740001+), and every copy has visits of its own (1,584) | check PAT-01 (same cleaned name, birth date, sex, city, region and registration date) | 424 · 10.5 per 1,000 patients | **Q3:** 250 readmissions hidden. **Q1:** distinct patients over-counted | bug |
| 7 | RDM-01..04, RDM-08..11, RDM-14, RDM-15, RDM-19 | **The readmission definition has holes.** Literal rate 24.2% (30.0% inpatient, next visit within 30 days); the wording itself is ambiguous (three readings: 24.1–25.0% of closed visits); planned returns (1,645, 782 in Oncology), outpatient index visits (18,376), follow-up appointments, same-day returns, open stays, the last 30 days | checks RDM-01..18; waterfall closing each hole | 33,463 naive readmissions · 241.3 per 1,000 visits | **Q3:** 30.0% → 21.60% inpatient once closed (20.35% if deaths are trusted, RDM-19); the naive ranking blames Oncology wrongly | unclear (definition) |
| 8 | ENC-11, REL-05, REL-13, RDM-12, ENC-20, REL-12 | **Duplicate visits**: 261 empty copies of real visits (the 262nd match is two real visits), all in the 1135001+ ID block, which also holds 882 ordinary visits | check ENC-11 (same patient, provider, date, visit type) | 262 · 1.9 per 1,000 visits | **Q3:** false same-day readmissions (173). **Q1:** double counting | bug |
| 9 | ENC-10, ENC-15, RDM-17, DIA-10, PRC-06, FLD-38 | **Discharged 1 to 4 days before admission** (102 of them outpatient visits, ENC-15); explains every diagnosis (314) and procedure (159) dated outside its visit | check ENC-10 | 180 · 1.3 per 1,000 visits | **Q3:** the 30-day clock starts on a wrong date | bug |
| 10 | PHX-02, PHX-11, ENC-03 | **Provider department history before July 2025 is lost.** The department is recorded only from the system upgrade; specialty can't fill the gap (PHX-09) | checks PHX-01..12; one move date fitted per provider (29 movers, 111 stray visits) | 52,035 visits · 375.2 per 1,000; about 21 moves estimated unseen | **Compliance:** "where they were at the time" can't be shown before July 2025 for 37.5% of visits | real edge case (information lost) |
| 11 | DIA-01, DIA-02, DIA-04, DIA-05 | **ICD-10 codes stored without their dot** (I639 for I63.9): 37 codes for 20 conditions; plus 2,100 copied diagnosis rows | checks DIA-01..05 | 15,114 · 59.1 per 1,000 diagnoses | **Q2:** 17 conditions appear twice unless the dot is restored (safe: code and description agree, DIA-03) | bug |
| 12 | FLD-17, ENC-22 | **Emergency and inpatient stays are indistinguishable** (average 2.90 vs 2.87 days, same spread) | crosstab FLD-17 (V = 0.0156) | 57,369 visits compared · 413.7 per 1,000 | **Q1:** the emergency / inpatient split is a label. **Q3:** an "inpatient only" rule rests on it | unclear |
| 13 | ENC-07, ENC-08, ENC-09, RDM-14 | **Open visits**: 565 without a discharge date, 312 of them older than the last month (never closed); all carry an outcome | checks ENC-07..09 | 312 never closed · 2.2 per 1,000 visits | **Q3:** lost starting points; impossible outcomes | bug |
| 14 | ENC-14, RDM-11 | **Overlapping visits**: a visit starts before the same patient's previous one ended | check ENC-14 (window function: previous visit per patient) | 1,439 · 10.4 per 1,000 visits | **Q3:** negative gaps drop out silently | unclear |
| 15 | BIL-01 | **Duplicate bills**: the last 420 bill IDs copy earlier bills | check BIL-01 | 420 · 3.1 per 1,000 bills | **Q4:** money counted twice | bug |
| 16 | BIL-03, BIL-02, REL-02, REL-01 | **Bills for visits that don't exist** (IDs 2000451–2099463, 636,177.56 charged, nothing paid); no foreign keys anywhere | checks BIL-03, REL-01, REL-02 (anti-joins) | 311 · 2.3 per 1,000 bills | **Q4:** charges with no specialty or month | bug |
| 17 | BIL-04, FLD-52 | **Negative charges**: flipped signs, not refunds (they stand alone and match normal charges in size) | check BIL-04 + sizes by visit type | 141 · 1.0 per 1,000 bills | **Q4:** each subtracts a normal bill | bug |
| 18 | ENC-02, PRO-11, FLD-13, SPA-09 | **Visits by unknown providers** (IDs 9001–9995); every provider is a doctor, no nurses or physician assistants | checks ENC-02, PRO-11 | 240 · 1.7 per 1,000 visits | **Q1, Q3, Q4:** no provider specialty; 144 attributable through their procedures (PRC-08) | unclear |
| 19 | FLD-06, FLD-07, PAT-17 | **Paediatrics visits are no more often children than any other** (19.2% vs 18.4% under 18) | check FLD-06; crosstab FLD-07 (V = 0.0058) | 10,716 adult visits · 77.3 per 1,000 visits | **Q1, Q3, Q4:** "Paediatrics" doesn't mean children in this extract | unclear |
| 20 | DIA-06, DIA-07, FLD-37 | **More than one primary diagnosis** on a visit; 362 visits after removing copies | checks DIA-06, DIA-07 | 1,515 · 10.9 per 1,000 visits | **Q2** if it uses primary diagnoses only | bug |
| 21 | FLD-26, FLD-27, ENC-25 | **Transfers can't be linked**: arriving as a transfer is unrelated to the previous visit ending "transferred" (8.1% vs 8.2%) | crosstab FLD-27 (V = 0.0003); check FLD-26 | 144 · 1.0 per 1,000 visits | **Q3:** transfers can be counted, not stitched into one stay | unclear |
| 22 | DIA-18, DIA-19, DIA-12..15, FLD-30..35, PRC-10, PRC-13, FLD-40, FLD-41 | **Clinical codes ignore the patient's sex and age** (delivery and female breast cancer on men's names as often as any code; newborn codes at every age) | crosstabs FLD-32, FLD-35, FLD-41 using first names as independent evidence (V ≤ 0.003) | 12,631 newborn codes over age 1 · 49.4 per 1,000 diagnoses | **Q2:** impossible combinations reported as real | bug |
| 23 | PRO-06, PRO-07, PRO-16, FLD-10, FLD-11 | **The "active" flag means nothing**: all 12 "inactive" providers saw patients in the last 30 days | check PRO-07; crosstab FLD-11 | 12 · 37.7 per 1,000 providers | **Q1, Q3, Q4** if a report filters on it | bug |
| 24 | BIL-18, FLD-54 | **Specialty doesn't move the price** once visit type is known; Oncology inpatient stays are cheaper (median 4,702 vs about 6,400) | crosstab FLD-54 | (all bills compared) | **Q4:** revenue by specialty reflects visit mix and volume, not price | unclear |

**Lower risk (ranks 25–34), one line each:**
25. ENC-01: 95 visits by unknown patients, IDs 999xxx (0.7 per 1,000 visits); whether they are test records is unknown. Unclear.
26. ENC-23, FLD-18, FLD-19: admission source barely depends on visit type; 9,476 outpatients arrive by ambulance (68.3 per 1,000). Unclear; no question uses it.
27. ENC-13, PAT-07..09, FLD-05: 1,715 impossible birth dates (42.3 per 1,000 patients; the three checks overlap by 28), 139 visits before birth. Bug; no question uses age.
28. PAT-04, PAT-05, PAT-06, FLD-01, FLD-02, PAT-15: sex carries no information (9 spellings; every code has about 44% men's names; V = 0.0049). Bug; no question uses sex.
29. PAT-10, FLD-03, FLD-04, PAT-16: region ignores city, 36,452 mismatches (899.6 per 1,000 patients). Bug; no question uses geography.
30. PAT-02: 77 patients share name and birth date but differ elsewhere (1.9 per 1,000). Unclear.
31. PAT-03: 380 names with wrong capitals or extra spaces, all in the 740001+ block (9.4 per 1,000). Bug.
32. BIL-05: 436 bills paid more than charged (3.2 per 1,000 bills). Unclear.
33. PRC-07: 112 procedures dated after the data ends, all on still-open visits (0.9 per 1,000). Unclear.
34. PRO-01: two pairs of providers share name, specialty and department, with separate NPIs and full workloads. Unclear.

**Checked and clean** (found nothing, or confirmed a link as it should be): SPE-01..06; DEP-01..06, DEP-09..11;
PRO-04, PRO-05, PRO-08..10, PRO-12..15, PRO-17; PAT-12, PAT-13; ENC-04..06, ENC-19; DIA-03, DIA-08, DIA-09,
DIA-16, DIA-17; PRC-01..05, PRC-11, PRC-12, PRC-15; BIL-11, BIL-13..15, BIL-17; REL-04, REL-07..09, REL-14, REL-16;
PHX-07; SPA-04; FLD-08, FLD-09, FLD-12, FLD-14..16, FLD-23, FLD-25, FLD-28, FLD-29, FLD-42, FLD-43, FLD-47, FLD-51;
SCL-01..10.

## 4. Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Blank department on older visits | The column arrived with the July 2025 upgrade (schema comment); always filled after | ENC-03: 57,434, all before 2025-07-01; ENC-04: 0 |
| Open visits in the last month | Patients still admitted when the extract was taken | 253 of 565 admitted in Aug 2026 (ENC-07) |
| Two doctors with the same name | Different specialty or department, unique NPI | PRO-02: 108; PRO-04: 0 |
| Tema General has only 9 departments | No Neurology, Oncology or Psychiatry service there | DEP-07: 3 |
| Visits with no procedure | Consultations; they still have a diagnosis and a bill. Q2's base is the visits with all three | PRC-09: 54,152; REL-10: 51,346; REL-11: 84,536 |
| Planned readmissions | A real outcome: exclude from unplanned rates, don't delete | 4,961 visits (encounters profile); RDM-04 |
| Gaps in the encounter IDs | Nothing references the 39 missing IDs | ENC-18 |
| Diagnoses and procedures dated outside their visit | The visit's own dates are reversed; their dates are fine | DIA-10: all 314, PRC-06: all 159 on ENC-10 visits |
| A procedure by a provider other than the visit's | Only where the visit's provider is unknown; the performer is real | PRC-08: all 208 on ENC-02 visits |
| Empty visits as data still to arrive | Spread over all 24 months; diagnoses and bills are dated at admission | REL-07, REL-14, REL-16 |
| Hospital name repeated on every department | Redundant but always consistent | DEP-03, DEP-04: 0; DEP-08 |
| Charges that differ hugely between visits | They follow visit type (inpatient median 6,237, outpatient 220): real | BIL-17, FLD-47 (V = 0.82) |
| Bills dated on the admission day | Consistent on every bill: bill month = visit month | BIL-11: 0 exceptions |
| NPIs that fail the check digit | Synthetic numbers, but unique | PRO-03: 290; PRO-04: 0 |
| Patients with no visits | Registered, not seen in the two years | PAT-11: 14 |

## 5. Unreliable columns

From [`findings/field_reliability/column_reliability.md`](../findings/field_reliability/column_reliability.md):
of 50 columns, 26 are reliable, 16 usable after cleaning, 7 unreliable, 1 has expected gaps.

| Column | Why it can't be used | Used by |
| --- | --- | --- |
| `encounters.discharge_disposition` | impossible deaths, no link to visit type; only `planned_readmission` behaves plausibly | **Q3** (the only unreliable column a question needs) |
| `billing.payment_status` | contradicts the amounts on 60% of bills; no signal | none (Q4 uses the amounts) |
| `encounters.admission_source` | independent of visit type and of transfers | none |
| `patients.sex` | independent of first name | none |
| `patients.region` | independent of city | none |
| `providers.active` | "inactive" providers are fully busy | none |
| `providers.npi` | synthetic (290 of 318 fail the check digit) | none |

And one column that looks reliable but isn't what it seems: `encounters.specialty_id` is today's specialty, not the
specialty at the time (rank 1); reports must take the specialty from the department (from July 2025) or from the
provider's history.

## 6. What couldn't be verified

Only the owners of the clinical system can answer these:

- **Providers 9001–9995** (240 visits): staff missing from the extract (nurses, physician assistants?) or bad IDs?
- **Patients 999xxx** (95 visits): test records?
- **The 2,545 empty visits** that aren't copies: cancellations, no-shows, or failed loads?
- **Deaths:** when a patient is seen after a recorded death, is the "expired" outcome wrong, or the later visit?
- **The 96 patients** in the second-import block who match no earlier patient: new patients, or duplicates with
  changed details? And the 77 name + birth date matches: one person or two?
- **Provider moves before July 2025:** how many happened (about 21 is an estimate) and when?
- **Clinical coding:** codes ignore patient sex, age and visit type, and treatments ignore diagnoses. Is the extract
  synthetic or anonymised in a way that broke these links?
- **The extract date:** procedures are dated up to 2026-09-21, three weeks after the last admission.
- **Currency** of the charges: not stated in the extract. NHIS, Ghana's national health insurer, is the payer on
  67,940 of 136,612 bills (`findings/output/billing_profile.txt`), which points to cedis; the clinical system's
  owners should confirm it.

## 7. What this means for the design

One line per top risk; the decisions are made in the ADRs, not here.

| Risk | Handled in |
| --- | --- |
| Visit specialty overwritten (PHX-13) | `decisions/0004-provider-department-history.md` (specialty at the time from the provider history) and `decisions/0001-fact-table-grain.md` (which specialty the fact carries) |
| Unreliable outcome / readmission holes (ENC-24, RDM) | `decisions/0006-readmission-definition.md` |
| Q2 pairs at chance level, many-to-many double counting (FLD-46, DIA-04) | `decisions/0002-diagnosis-procedure-many-to-many.md` |
| Payment status vs money; charged or collected (BIL-10) | `decisions/0001-fact-table-grain.md` (the revenue measures on the fact) |
| Empty visits and duplicates (REL-03, ENC-11, PAT-01) | `decisions/0001-fact-table-grain.md` (what counts as one encounter and one patient) |
| Provider history lost before July 2025 (PHX-11) | `decisions/0004-provider-department-history.md` |
| Questions too slow, indexes no help (benchmarks, indexing experiment) | `decisions/0003-pre-computation.md` |
| Late data only up to 25 days (REL-15) | `decisions/0005-refresh-and-concurrency.md` (how far back each refresh reloads) |
