# Field reliability: can each column be trusted?

Phase 1 (the table checks) asked "is this value well formed?". This area asks a harder question: **does the value
mean anything?** A column can be perfectly formatted and still carry no information. In the patients table, every
sex code (M, F, 1, 2, Male, Female, U, blank) has about 44% patients with men's first names: M is no more male than
F. That is not a spelling problem; the column can't be trusted.

## The five kinds of problem tested

1. **Format inconsistency:** one meaning, several spellings (sex codes, undotted ICD-10 codes, name capitals).
   Mostly found in the table checks; listed per column in `column_reliability.md`.
2. **Missing:** blank values, and whether they are expected (department before July 2025) or not.
3. **Impossible or implausible values:** births in the future, negative charges, deliveries on newborns.
4. **Cross-field contradiction:** two fields that should agree and don't (city vs region, status vs amount paid).
5. **No signal:** two fields that should be related but behave as if the other didn't exist.

## How "no signal" is tested, in plain English

Take two fields that should be related, for example the patient's sex code and whether their first name is a man's
name. Put them in a table (a crosstab): one row per sex code, one column per kind of name, counting patients in
each cell.

- If the sex code means something, the share of men's names will be very different from row to row (high under M,
  low under F).
- If it means nothing, every row will show roughly the same share as the whole table.

Two numbers summarise the table:

- **Largest gap:** the biggest difference, in percentage points, between any row's share and the overall share.
- **Cramér's V:** one number from 0 to 1 that measures how strongly the two fields are linked. 0 = no link at all;
  1 = one field completely decides the other. It is computed in SQL from the chi-square statistic (a standard
  measure of how far the table is from "no link").

**Rule of thumb used here:** V below 0.05 **and** every row within 3 points of the overall share = **no signal**.
At this size (tens of thousands of rows) even tiny real effects show up, so a V below 0.05 with gaps under 3 points
means the link is too weak to matter.

**What "no signal" does and doesn't say:** the two fields are *independent in this extract*. That is what the
numbers show. It doesn't prove the values were generated at random, and it doesn't always say which of the two
fields is the faulty one; each finding says which is more likely, and why.

**The test works:** four positive controls, fields that must be linked, come out at V = 0.96 to 1.00 (provider
specialty vs department FLD-09, diagnosis code vs description FLD-29, visit provider vs performing provider FLD-43,
visit vs provider department FLD-15), and charges vs visit type at V = 0.82 (FLD-47). So when a pair scores
V = 0.005, that is a real absence of signal, not a blind test.

## Headline results

| Area | What the tests show | Key IDs |
| --- | --- | --- |
| patients | Sex carries no information; region ignores city; Paediatrics visits are no more often children than any other | FLD-01, FLD-04, FLD-07 |
| providers | The `active` flag says nothing about activity; the visit department is reliable (95.5% match) | FLD-11, FLD-15 |
| encounters | Emergency and inpatient stays are indistinguishable; admission source and disposition barely depend on visit type (outpatients "die" as often as inpatients); transfer arrivals are unrelated to transfer discharges; the visit specialty agrees with the provider 99%, but both are the current specialty (revised in Phase 5: PHX-13, SPA) | FLD-17, FLD-20, FLD-21, FLD-27, FLD-23 |
| diagnoses | Codes ignore the patient's sex (even judged by first names), age and the kind of visit, except breast cancer | FLD-32, FLD-35, FLD-36 |
| procedures | Procedures don't follow their diagnoses: every clinically expected pair is at chance level except breast cancer + chemotherapy (lift 1.73); appendectomies have appendicitis on only 9.6% of visits | FLD-44, FLD-46 |
| billing | Charges are real (follow visit type); payment status and payer say nothing about the money; specialty doesn't move the price | FLD-47, FLD-49, FLD-54 |

**What it means for the four questions:**
- **Q1 (workload):** visit counts are usable; specialty must come from the department or the provider at the time, not the visit specialty (Phase 5, SPA). The
  emergency/inpatient split is a label, not a different kind of stay.
- **Q2 (conditions and treatments):** pairs can be counted correctly, but only one combination in this extract is
  real (breast cancer + chemotherapy). Every other "common combination" is what random pairing produces.
- **Q3 (readmissions):** the exclusions for deaths and transfers rest on `discharge_disposition`, which barely
  behaves like an outcome; only `planned_readmission` looks plausible. Transfers can be counted, not stitched.
- **Q4 (revenue):** charges are trustworthy; collected revenue must come from `paid_amount`, never the status.

**Risk is ranked by the four questions.** Sex, region and birth date are among the least reliable columns, but no
Q1–Q4 answer depends on them, so they are **low risk**. The disposition (Q3) and the code-to-code link (Q2) carry
the high risks.

## Files

| File | What |
| --- | --- |
| `field_reliability_<table>.sql` | One file per table (patients, providers, encounters, diagnoses, procedures, billing): contradiction counts, signal tests and crosstabs |
| `_signal_test.sql` | The shared statistics (chi-square, Cramér's V, largest gap, verdict), included by every table file |
| `field_reliability_findings.md` | One row per FLD finding, grouped by table |
| `column_reliability.md` | **The register:** every column of all 8 tables with its verdict and what the reporting layer should do with it |
| `cleaning_rules.md` | One numbered rule per problem (STANDARDISE, FLAG, NULL+LOG, UNKNOWN MEMBER, EXCLUDE+LOG); not applied yet |

The table files create temporary views (session-only, gone when psql exits) so the statistics can be shared; nothing
in the `clinical` schema is touched.

## How to regenerate

```bash
for t in patients providers encounters diagnoses procedures billing; do
  ./scripts/psql.sh findings/field_reliability/field_reliability_$t.sql > findings/output/field_reliability_$t.txt
done
# or everything: ./findings/run_all_checks.sh
```
