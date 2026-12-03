# Relationships between tables

How the eight clinical tables link together, whether those links hold, and what shapes a visit comes in. This
area is not a single table, so it has checks and exports but no column profile.

```
specialties ─┬─< providers >─── departments
             │        │                │
             └──< encounters >─────────┘ (department only from 2025-07-01)
                 │    │    │
   diagnoses >───┘    │    └───< billing
   procedures >───────┘ (also points to providers)
patients ──< encounters
```

## Headline numbers (from `relationships_checks.sql`)

- **No foreign keys exist** in the clinical schema (REL-01): nothing stops a row pointing at nothing.
- **646 child rows point at nothing** across the 10 links (REL-02): 95 visits with unknown patients, 240 visits with
  unknown providers, 311 bills for visits that don't exist. The other 7 links are intact.
- **Visits come in only three shapes:**

  | Diagnosis | Procedure | Bill | Visits | Notes |
  | --- | --- | --- | --- | --- |
  | no | no | no | 2,806 | empty (REL-03); all in IDs 1135001–1138727 |
  | yes | no | yes | 51,346 | consultation without a procedure (REL-10) |
  | yes | yes | yes | 84,536 | Q2's base (REL-11) |

  A diagnosis and a bill always come together (REL-08 = 0), and a procedure never appears without them
  (REL-09 = 0). So a visit is either fully documented or completely empty.
- **The 2,806 empty visits** all sit in the 1135001+ ID block (REL-04 = 0). 261 are duplicate copies (REL-05); the
  other 2,545 are not (REL-06). Every one of the 24 months has empty visits (REL-07 = 0 months without), 44 to 152 a
  month: **not late-arriving data**.
- The 1135001+ block also holds 882 ordinary, documented visits (REL-12).
- Of the 262 "duplicate" visits (ENC-11), 261 are empty copies. The remaining one (REL-13) is a pair with different
  discharge dates and outcomes, each with its own diagnoses and bill: two real visits, not a copy.

## Late-arriving data: how far back must a refresh reload?

If diagnoses, procedures or bills were loaded days or weeks after their visit, the latest months would
look emptier than older ones, and each refresh would have to reload a long window. The evidence says
they are not late:

- **Empty visits don't cluster in time:** no month has more than twice the overall empty-visit rate
  (REL-14 = 0); the 2,806 empty visits are spread over all 24 months, 44 to 152 a month (REL-07).
- **Diagnoses and bills arrive with the visit:** no diagnosis is dated after the admission day (REL-16 = 0),
  and every bill is dated on the admission day (BIL-11).
- **Only discharges and procedures arrive later:** up to 25 days after admission (REL-15); 99% within 14 days
  (discharge) and 9 days (procedure).

**Consequence for the refresh design:** a rolling reload of the last 31 days of admissions, plus every visit
still open, picks up all late discharges and procedures seen in this extract. Older months don't need
reloading for late data; the empty visits are a standing feature of the source, not a loading delay.

## Exports

CSV files in `exports/`, made by `scripts/export_relationships.sh` from `relationships_exports.sql`. IDs and
aggregates only; visits always counted as distinct encounter IDs; ICD-10 codes in standard dotted form.

| File | What it shows | The one thing to notice |
| --- | --- | --- |
| `diagnosis_procedure_pairs.csv` | All 300 condition × procedure pairs: visits together, expected if paired at random, and lift (actual ÷ expected) | Only breast cancer (C50.911) + chemotherapy (96413) beats chance: lift 1.729 (1,619 visits vs 936 expected). Every other pair sits between 0.86 and 1.13 |
| `diagnosis_codes.csv` | Each stored code spelling with its standard form, rows, visits and share of its condition | Every undotted spelling holds 6.3–7.4% of its condition's rows; A09, I10 and O80 have no undotted form |
| `procedure_codes.csv` | Each procedure code with rows, visits, and visits by visit type | Hip replacements (27130) are on 4,896 outpatient visits and 1,757 inpatient: procedures barely follow visit type |
| `visit_coverage_by_month.csv` | Per month and visit type: visits with a diagnosis, a procedure, a bill, and empty visits | Empty visits appear in every month and every visit type: the gaps don't cluster in time |
| `children_per_visit.csv` | How many visits have each count of diagnoses, procedures and bills, by visit type | A visit can carry up to 6 diagnoses × 3 procedures, and some carry 2 bills: joining them multiplies rows, so visit counts must stay distinct |
| `orphan_ids.csv` | Every missing parent ID and how many child rows reference it | 619 missing IDs, all in three own ranges: patients 999xxx (92 IDs), providers 9001–9995 (218), visits 2000451–2099463 (309) |
| `provider_workload.csv` | Per provider: specialty, current department and hospital, visits, distinct patients, first and last visit, departments seen in encounters | 29 providers have visits recorded in two departments: the raw evidence of department moves (provider history topic) |
| `specialty_hospital_matrix.csv` | Every specialty in every hospital: the department providing it and its visits (from 2025-07-01) | Oncology, Neurology and Psychiatry at Tema General have no department and 0 visits (DEP-07) |

## How to regenerate

```bash
./scripts/psql.sh findings/relationships/relationships_checks.sql > findings/output/relationships_checks.txt
./scripts/export_relationships.sh
```
