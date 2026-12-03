# Baseline: the four questions against the clinical schema as-is

The "before" numbers. Each question is answered literally against `clinical`, exactly as delivered (no indexes
beyond the primary keys, no foreign keys), the way a competent analyst would on the existing schema: correct and
readable, neither deliberately slow nor tuned. No cleaning and no duplicate removal: this is the as-is answer.

| File | Question | Rows returned | Key assumptions (full list in each file's header) |
| --- | --- | --- | --- |
| `queries/q1_specialty_workload.sql` | Encounters and distinct patients by specialty, visit type and month | 864 (12 × 3 × 24) | every visit counts, duplicates and empty visits included |
| `queries/q2_conditions_treatments.sql` | Diagnosis-procedure combinations, most common first | 555 (37 stored codes × 15 procedures) | counted as distinct visits; ICD-10 codes as stored, so 17 conditions appear under two spellings (DIA-01) |
| `queries/q3_readmissions.sql` | 30-day readmission rate by specialty | 12 | the brief's definition literally: any discharge followed by any new visit of the same patient within 0–30 days, no exclusions (25.0% overall at 1×, matching RDM-03); holes in `findings/readmission` |
| `queries/q4_revenue.sql` | Revenue by specialty by month | 288 (12 × 24) | both charged and collected (`paid_amount`); payment status not used (BIL-10); orphan bills drop out on the join (BIL-03) |

**Specialty, in all four:** the department's name where the visit records one (from 2025-07-01: where the provider
worked at the time), otherwise the provider's specialty (the schema keeps only the current one), otherwise the
visit's own `specialty_id` (only for the 240 visits by unknown providers). The visit's `specialty_id` is not used
for known providers, because it is the provider's current specialty copied onto past visits (PHX-13, SPA-06).
Rebuilding the specialty at the time before July 2025 needs the provider history backfill, which the source schema
doesn't have; it belongs to the reporting layer.

The query files contain no `SET search_path`: the benchmark harness sets the schema, so the same files run against
`clinical_indexed` in the indexing experiment. To run one by hand, open psql on the database you want and include
the file (the repo is mounted at `/work` in the container):

```bash
DB=healthtech_4x ./scripts/psql.sh
# then, at the psql prompt:
#   SET search_path TO clinical, public;
#   \i /work/baseline/queries/q1_specialty_workload.sql
```

Timings, plans and the explanation of why each query is slow: `benchmarks/results.md`.
