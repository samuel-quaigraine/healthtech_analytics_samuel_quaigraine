# Column reliability register

Every column of the 8 clinical tables, with a verdict and what the reporting layer should do with it. This is the
register the load scripts follow; the rules it cites are in `cleaning_rules.md` (R-xx).

Verdicts:
- **reliable**: use as is.
- **usable after cleaning**: use once the named rule is applied.
- **unreliable: don't use**: carries no trustworthy information; keep the raw value for lineage, never base an
  answer on it.
- **expected gaps**: blank for a documented reason; represent the gap explicitly.

Risk follows the four questions: an unreliable column that no Q1–Q4 answer uses (sex, region, NPI) is low risk.

## specialties

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| specialty_id | reliable | SPE-01..06, FLD-09 | Q1, Q3, Q4 | Key of the specialty dimension |
| specialty_name | reliable | SPE-01..03 | Q1, Q3, Q4 | Specialty label as is (British spelling) |

## departments

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| department_id | reliable | DEP-01..11 | provider history | Key of the department dimension |
| department_name | reliable | DEP-05, DEP-06, FLD-09 | provider history | Label; equals a specialty name |
| hospital_id | reliable | DEP-02..04 | provider history | Hospital attribute of the department |
| hospital_name | reliable | DEP-03, DEP-04, DEP-08 | provider history | Hospital label; repeated per row but always consistent |

## providers

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| provider_id | reliable | PRO-01..15 | Q1, Q3, Q4 (via specialty) | Natural key of the provider dimension (Type 2: one row per department period) |
| full_name | reliable | PRO-01, PRO-02, PRO-15 | none | Display only; never merge providers on name (R-30) |
| specialty_id | reliable | PRO-08, FLD-09, FLD-23 | Q1, Q3, Q4 | Provider's specialty; agrees with the visit specialty on 99% |
| department_id | reliable (current only) | PRO-09, PRO-10, FLD-15 | provider history | Current department only; past periods rebuilt from encounters (provider history topic) |
| npi | unreliable: don't use | PRO-03 (290 of 318 fail the check digit) | none | Keep raw; never use to identify or de-duplicate |
| active | unreliable: don't use | PRO-07, FLD-10, FLD-11, PRO-16 | none | Keep raw; never filter reports on it (R-22) |
| hired_at | reliable | PRO-12, PRO-13, FLD-12 | none | Attribute; consistent with all visits |

## patients

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| patient_id | usable after cleaning | PAT-01, PAT-14 | Q1 (distinct patients), Q3 | Map the 424 duplicate copies to their original ID (R-04); flag the 77 name + DOB matches without merging (R-05) |
| first_name | usable after cleaning | PAT-03 | none | Trim and fix capitals for matching (R-03); never used to infer sex (R-01) |
| last_name | usable after cleaning | PAT-03 | none | As first_name (R-03) |
| date_of_birth | usable after cleaning | PAT-07..09, FLD-05, FLD-07 | none | Set the 1,715 impossible dates to unknown and log them (R-06). Note: ages don't match Paediatrics or age-specific codes (FLD-07, FLD-35) |
| sex | unreliable: don't use | PAT-04..06, FLD-01, FLD-02, PAT-15 | none | Standardise spellings to M / F / Unknown for lineage (R-01), but base nothing on it; never correct it from names |
| city | usable after cleaning | PAT-10, FLD-03, FLD-04 | none | Keep, with a city/region conflict flag (R-07); not used by any question |
| region | unreliable: don't use | PAT-10, FLD-04, PAT-16 | none | Keep raw only; independent of city, likely noise |
| registered_at | reliable | PAT-12 | none | Attribute; all dates before the data window |

## encounters

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| encounter_id | reliable | ENC-18 | Q1–Q4 | Grain of the fact table; the 39 ID gaps hide nothing |
| patient_id | usable after cleaning | ENC-01, PAT-01 | Q1, Q3 | Re-point to the original patient where the patient is a duplicate copy (R-04); unknown patients (95 visits) to an "Unknown patient" member (R-10) |
| provider_id | usable after cleaning | ENC-02, PRC-08, FLD-43 | Q1, Q3, Q4 (via provider) | Unknown providers (240 visits) to an "Unknown provider" member (R-11); 144 can be attributed through their procedure's performer, logged |
| department_id | expected gaps | ENC-03, ENC-04, FLD-15 | provider history | Blank before 2025-07-01 → "Not recorded" member (R-12); reliable after (95.5% match) |
| visit_type | usable after cleaning | ENC-15, FLD-16, FLD-17, ENC-22 | Q1, Q3 | Use as recorded. Outpatient is a distinct kind of visit; emergency vs inpatient is a label only (identical stays), which reports must say |
| admission_date | reliable | ENC-19, BIL-11 | Q1, Q3, Q4 | Month for Q1 and Q4; start of the Q3 clock |
| discharge_date | usable after cleaning | ENC-07, ENC-08, ENC-10 | Q3 | Reversed dates (180) → unknown and logged (R-13); open visits flagged (R-14); the 253 from Aug 2026 are real open stays |
| admission_source | unreliable: don't use | FLD-18, FLD-19, FLD-26, FLD-27, ENC-23, ENC-25 | none | Keep raw; can't be used to stitch transfers |
| discharge_disposition | unreliable: don't use (except `planned_readmission`) | ENC-09, ENC-12, ENC-21, FLD-20, FLD-21, ENC-24 | Q3 | Keep raw with flags (R-14, R-15). Q3 can't rely on `expired` or `transferred` to exclude visits, so it shows the rate with and without those exclusions. `planned_readmission` behaves plausibly (2× after inpatient stays) |
| specialty_id | usable after cleaning | ENC-06, ENC-16, FLD-23, FLD-25, ENC-26; revised by PHX-13, SPA-06, SPA-07 | Q1, Q3, Q4 | Not the specialty at the time: it is the provider's *current* specialty written onto past visits (4,737 pre-move visits mislabelled) plus about 1% noise. Report under the recommended rule instead (R-17: department's specialty from July 2025, else the provider's specialty at the time); keep this column only for unknown providers |

## diagnoses

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| diagnosis_id | reliable | DIA-04 | Q2 | Row key; drop exact copies (R-19) |
| encounter_id | reliable | DIA-09 | Q2 | Link to the visit; no orphans |
| icd10_code | usable after cleaning | DIA-01, DIA-02, DIA-03, FLD-29; caveats FLD-32, FLD-35, FLD-36 | Q2 | Restore the dot (R-02). A consistent label, but clinically independent of the patient and visit (caveat for Q2) |
| icd10_description | reliable | DIA-03, FLD-29 | Q2 | Condition label |
| is_primary | usable after cleaning | DIA-06..08, FLD-37 | Q2 (if primary only) | After dropping copies, flag the 362 visits with several primaries (R-20) |
| diagnosed_at | usable after cleaning | DIA-10, FLD-38 | none | Out-of-visit dates all come from reversed visit dates (R-13) |

## procedures

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| procedure_id | reliable | PRC-02 | Q2 | Row key; no copies |
| encounter_id | reliable | PRC-04 | Q2 | Link to the visit; no orphans |
| cpt_code | reliable | PRC-01, PRC-12; caveats FLD-39, FLD-41, FLD-46 | Q2 | Procedure label as is. Independent of its diagnoses except chemotherapy (caveat for Q2) |
| cpt_description | reliable | PRC-01 | Q2 | Procedure label |
| performed_at | usable after cleaning | PRC-06, PRC-07 | none | Flag the 112 dated after the data end (R-23); out-of-visit dates come from reversed visits (R-13) |
| provider_id | reliable | PRC-05, FLD-42, FLD-43 | attribution of ENC-02 | Performer; equals the visit provider wherever that is known |

## billing

| Column | Verdict | Evidence | Used by | What the reporting layer does |
| --- | --- | --- | --- | --- |
| billing_id | reliable | BIL-01 | Q4 | Row key; drop the 420 copies (R-24) |
| encounter_id | usable after cleaning | BIL-02, BIL-03 | Q4 | Exclude the 311 orphan bills and log them (R-25) |
| charge_amount | usable after cleaning | BIL-04, FLD-47, FLD-52, BIL-17 | Q4 | Real amounts (follow visit type); correct the 141 flipped signs and log them (R-26) |
| payer_type | reliable (as a label) | BIL-15, FLD-50, FLD-53 | Q4 (optional breakdown) | Who pays; carries no signal about payment or status |
| billed_at | reliable | BIL-11, FLD-51 | Q4 | Always the admission date; revenue month = visit month |
| paid_amount | reliable | BIL-14, FLD-49 | Q4 ("collected") | The evidence of payment; flag the 436 overpaid bills (R-27) |
| payment_status | unreliable: don't use | BIL-06..10, FLD-48, FLD-49, BIL-16 | none | Keep raw with a conflict flag (R-28); never use for revenue |

## Summary

| Verdict | Columns |
| --- | --- |
| reliable | 26 |
| usable after cleaning | 16 |
| unreliable: don't use | 7 (npi, active, sex, region, admission_source, payment_status, and discharge_disposition except `planned_readmission`) |
| expected gaps | 1 (encounters.department_id) |
| **total** | **50** |

Of the unreliable columns, only `discharge_disposition` feeds a question (Q3), which makes it the highest-risk
column in the extract. The others are low risk: no Q1–Q4 answer depends on them.
