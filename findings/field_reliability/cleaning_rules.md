# Cleaning rules

One numbered rule per problem found in the diagnosis. The reporting layer's load scripts (`reporting/load/`) apply
them, and every rule that changes or drops a row writes it to the quality log (`reporting.quality_log`, defined in
`reporting/ddl/02_audit_tables.sql`). The log's retention and access are stated in the root
[`README.md`](../../README.md) ("Audit logs: retention and access"). The `clinical` schema itself is never changed.

Rule types:
- **STANDARDISE**: map variant spellings to one standard form (mapping table or expression).
- **FLAG**: keep both raw values unchanged and add a conflict flag; the decision on how to report it is made in an ADR.
- **NULL+LOG**: an impossible value becomes "unknown" in reporting; the raw value is kept in the log.
- **UNKNOWN MEMBER**: a missing or unknown reference points to an explicit "Unknown" / "Not recorded" row in the
  dimension, never to NULL.
- **EXCLUDE+LOG**: a duplicate or orphan row is left out of reporting and written to the log.

**Never infer a sensitive value.** Sex is never corrected from first names, and no clinical code is changed to fit a
patient: names and codes are used only as evidence that a field is unreliable.

## patients

| # | Rule | Type | Answers |
| --- | --- | --- | --- |
| R-01 | Map sex spellings to M / F / Unknown with ISO 5218: `1`, `M`, `m`, `Male` → M; `2`, `F`, `f`, `Female` → F; `U` and blank → Unknown. Kept for lineage only: the column carries no information (column register), so no report uses it | STANDARDISE | PAT-04, PAT-05, PAT-06, FLD-01, FLD-02 |
| R-03 | Trim spaces and set names to normal capitals (`initcap`) before any matching | STANDARDISE | PAT-03 |
| R-04 | The 424 duplicate copies (same cleaned name, birth date, sex, city, region, registration date) are left out of the patient dimension; their visits are re-pointed to the original patient ID; each mapping is logged | EXCLUDE+LOG | PAT-01, PAT-14 |
| R-05 | The 77 patients who share name and birth date but differ in another detail are NOT merged; flag them as possible duplicates | FLAG | PAT-02 |
| R-06 | Birth dates after the end of the data, before 1900, or after registration become unknown (age unknown); 1,715 rows logged (the three checks add up to 1,743; the 28 future dates are also after registration) | NULL+LOG | PAT-07, PAT-08, PAT-09, FLD-05 |
| R-07 | Keep city and region as recorded and add a `city_region_conflict` flag; region is not used by any report | FLAG | PAT-10, FLD-03, FLD-04, PAT-16 |

## encounters

| # | Rule | Type | Answers |
| --- | --- | --- | --- |
| R-08 | The 261 empty duplicate visits (same patient, provider, admission date and visit type as a lower ID, no diagnosis, procedure or bill) are left out and logged. The one non-empty "duplicate" pair (REL-13) is kept as two visits | EXCLUDE+LOG | ENC-11, REL-05, REL-13 |
| R-09 | The other 2,545 empty visits (no diagnosis, procedure or bill) are kept with an `is_empty_visit` flag; whether Q1 and Q3 count them is decided in an ADR | FLAG | REL-03, REL-06 |
| R-10 | Visits whose patient ID isn't in `patients` (95 visits, 92 IDs in 999xxx) point to an "Unknown patient" member | UNKNOWN MEMBER | ENC-01 |
| R-11 | Visits whose provider ID isn't in `providers` (240 visits, 218 IDs in 9001–9995) point to an "Unknown provider" member. For the 144 with a procedure by a known provider, that performer may be recorded as `attributed_provider`, logged as an attribution, never overwriting the raw ID | UNKNOWN MEMBER | ENC-02, PRC-08, PRC-15 |
| R-12 | Visits before 2025-07-01 have no department: point to a "Not recorded" department member | UNKNOWN MEMBER | ENC-03 |
| R-13 | Visits discharged before admitted (180): discharge date and length of stay become unknown, logged. Diagnoses and procedures dated outside those visits (314 / 159) are explained by this rule and need no fix of their own | NULL+LOG | ENC-10, DIA-10, PRC-06 |
| R-14 | Open visits (no discharge date, 565) keep their admission and get `is_open = true`; their discharge disposition is treated as not recorded (it can't be known before discharge), logged | NULL+LOG | ENC-07, ENC-08, ENC-09 |
| R-15 | Visits after the patient's first `expired` discharge (9,400) and patients with more than one `expired` visit (153) are kept, with `after_recorded_death` and `repeated_death` flags; the disposition itself is unreliable, so Q3 reports with and without the death exclusion | FLAG | ENC-12, ENC-21, FLD-20, FLD-21, ENC-24 |
| R-16 | Visits that start before the same patient's previous visit ended (1,439) get an `overlaps_previous` flag | FLAG | ENC-14 |
| R-17 | Report each visit under its specialty **at the time**. From 2025-07-01, use the department's specialty. Before that, use the provider's specialty at the time from the Type 2 provider dimension, which is a mover's old specialty before their move. Use the visit's own `specialty_id` only for unknown providers. Keep the raw visit specialty and flag where it differs (6,088 visits). Recommended in the specialty attribution topic and adopted in ADR 0001 | FLAG | ENC-16, FLD-22, PHX-13, SPA-01..10 |
| R-18 | Flag the 2,681 visits whose department name differs from the visit specialty | FLAG | ENC-17, FLD-24 |

## diagnoses

| # | Rule | Type | Answers |
| --- | --- | --- | --- |
| R-02 | Restore the ICD-10 dot: insert a dot after the 3rd character when the code is longer than 3 characters and has none (`I639` → `I63.9`); 15,114 rows. Safe because code and description agree one-to-one afterwards | STANDARDISE | DIA-01, DIA-02, DIA-03, FLD-28, FLD-29 |
| R-19 | Drop the 2,100 exact copies (rows identical apart from `diagnosis_id`) and log them | EXCLUDE+LOG | DIA-04, DIA-05 |
| R-20 | After R-19, flag the 362 visits that still have more than one primary diagnosis; don't pick one | FLAG | DIA-06, DIA-07, FLD-37 |
| R-21 | Keep codes that don't fit the patient's sex or age (O80 / C50.911 on men, O80 outside 10–60, Z38.00 over age 1) unchanged, with an `implausible_for_patient` flag; never change the code or the sex | FLAG | DIA-12..15, DIA-18, DIA-19, FLD-30..35 |

## procedures

| # | Rule | Type | Answers |
| --- | --- | --- | --- |
| R-23 | Flag the 112 procedures dated after the end of the data (`after_extract_end`) | FLAG | PRC-07 |
| R-29 | Keep obstetric delivery (59400) on patients coded male unchanged, with the same `implausible_for_patient` flag as R-21 | FLAG | PRC-10, PRC-13, FLD-40, FLD-41 |

## billing

| # | Rule | Type | Answers |
| --- | --- | --- | --- |
| R-24 | Drop the 420 exact duplicate bills (the last 420 bill IDs, identical apart from `billing_id`) and log them | EXCLUDE+LOG | BIL-01 |
| R-25 | Leave out the 311 bills whose visit doesn't exist (IDs 2000451–2099463; 636,177.56 charged, nothing paid) and log them | EXCLUDE+LOG | BIL-03, BIL-02 |
| R-26 | Correct the sign of the 141 negative charges (flipped signs, not refunds: they stand alone and match normal charges in size); keep the raw value and log the correction | STANDARDISE | BIL-04, FLD-52 |
| R-27 | Flag the 436 bills paid more than charged (`overpaid`); don't change either amount | FLAG | BIL-05 |
| R-28 | Keep `payment_status` raw with a `status_conflict` flag where it contradicts the amounts; revenue always comes from `charge_amount` (charged) and `paid_amount` (collected), never from the status | FLAG | BIL-06..10, BIL-16, FLD-48, FLD-49 |

## providers

| # | Rule | Type | Answers |
| --- | --- | --- | --- |
| R-22 | Keep `active` raw but never filter on it: all 12 "inactive" providers are seeing patients. If a report needs "active", derive it from recent visits instead | FLAG | PRO-06, PRO-07, PRO-16, FLD-10, FLD-11 |
| R-30 | Never merge providers on name: the 4 same-name / same-specialty / same-department rows and the 108 shared-name rows stay separate providers | FLAG | PRO-01, PRO-02 |

## Not cleanable: report as caveats

Some problems have no safe fix and must be stated, not repaired:

- **Q2:** conditions and procedures are independent of each other except breast cancer + chemotherapy (FLD-44..46,
  PRC-14). Cleaning can't create a link that the data doesn't have.
- **Q3:** `admission_source` can't stitch transfers (FLD-27), and `discharge_disposition` barely behaves like an
  outcome (FLD-20, FLD-21). The readmission rate must be shown with its holes, not "fixed".
- **Q1:** emergency and inpatient stays are indistinguishable (FLD-17); report them as labels.
- **Patients:** the clinical codes ignore patient sex and age (FLD-32, FLD-35), and Paediatrics visits are no more
  often children (FLD-07).
