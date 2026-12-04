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

## The answers

`./baseline/export_answers.sh` saves each query's full result as CSV in `results/4x/` and `results/12x/` (the
benchmark harness throws results away by design). 4× is the scale-up script's default; 12× is three times that
default. Because the scaled data repeats the sample's patterns (`findings/scaled_data`), every rate and ranking is
the same at 12×, with three times the counts.

What the as-is answers say at 4× (554,752 encounters), and why each must be read with care:

**Q1 Specialty workload** (`q1_specialty_workload.csv`, 864 rows): 554,752 visits; General Medicine is busiest
(64,196), then Oncology (61,700) and Paediatrics (53,832); General Surgery is quietest (31,140). Outpatient 322,704,
inpatient 117,880, emergency 114,168. Months range from 21,144 visits (Feb 2026) to 24,220 (May 2026).
*Caveats:*
- Includes 11,224 empty visits and 1,048 duplicate copies (REL-03, ENC-11 at 4×).
- Specialty before July 2025 is the provider's current one (PHX-13).
- Emergency and inpatient stays are indistinguishable (FLD-17).

**Q2 Conditions and treatments** (`q2_conditions_treatments.csv`, 555 rows): the most common pair is breast cancer
(C50.911) + chemotherapy (96413) on 6,272 visits; every other pair sits between 144 and 3,452 visits, median 2,760.
*Caveats:*
- 255 rows are the undotted spellings of the same conditions (DIA-01), so 17 conditions appear twice.
- Apart from breast cancer + chemotherapy, the pairs occur no more often than random pairing would produce (FLD-46).

**Q3 Readmissions** (`q3_readmissions.csv`, 12 rows): 25.0% overall (138,356 of 552,492 discharges). Oncology is
highest at 27.9%; every other specialty sits between 24.2% (Neurology) and 25.7% (General Surgery).
*Caveats:* this is the literal definition with every hole open (RDM-01..18). Oncology's lead comes from planned
chemotherapy returns; once the holes are closed all specialties sit at 19.4–21.2% and Oncology is average
(`findings/readmission/README.md`).

**Q4 Revenue** (`q4_revenue.csv`, 288 rows): 1,058.6 million charged and 734.5 million collected (69.4%) over the two
years. General Medicine brings the most (124.3 million charged), then Oncology (117.2) and Paediatrics (101.8);
General Surgery the least (60.8). Every specialty collects 68.0–70.8% of what it charges.
*Caveats:*
- Includes 1,680 duplicate bills and 564 negative charges, and excludes 1,244 bills for visits that don't exist
  (BIL-01, BIL-04, BIL-03 at 4×).
- Revenue by specialty reflects how many visits of each type a specialty has, not its prices (FLD-54).
- The currency is not stated in the extract.
