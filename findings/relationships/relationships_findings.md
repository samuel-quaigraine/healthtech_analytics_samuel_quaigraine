# Findings: relationships

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| REL-01 | The clinical schema has no foreign keys: only primary keys. Nothing enforces any link between tables | 0 | REL-01 | all: every link must be checked and handled by the reporting layer's load | real edge case (as delivered) | medium |
| REL-02 | 646 child rows point at nothing: 95 visits → unknown patients, 240 visits → unknown providers, 311 bills → unknown visits. The other 7 links are intact | 646 | REL-02 + detail; `orphan_ids.csv` | Q1, Q3 (unknown patients/providers), Q4 (orphan bills); see ENC-01, ENC-02, BIL-03 | bug | medium |
| REL-03 | 2,806 visits are empty: no diagnosis, no procedure, no bill | 2,806 | REL-03 | **Q1:** inflate workload by 2.0%. **Q3:** can act as index or return visits | unclear | high |
| REL-04 | All empty visits are in the 1135001+ ID block | 0 | REL-04 | none; makes them easy to identify | clean | low |
| REL-05 | 261 empty visits are duplicate copies (ENC-11) | 261 | REL-05 | Q1, Q3 as ENC-11 | bug | high |
| REL-06 | 2,545 empty visits are not copies: cancellations, no-shows or failed loads, can't tell which | 2,545 | REL-06 | Q1, Q3 as REL-03 | unclear | medium |
| REL-07 | Every month has empty visits (44 to 152 a month); they are not late-arriving data | 0 | REL-07 + detail; `visit_coverage_by_month.csv` | refresh design: no need to reload old months waiting for late diagnoses or bills | clean | low |
| REL-08 | A diagnosis and a bill always come together on a visit | 0 | REL-08 | none; a visit is either documented or empty | clean | low |
| REL-09 | No visit has a procedure without a diagnosis | 0 | REL-09 | none | clean | low |
| REL-10 | 51,346 visits have a diagnosis and a bill but no procedure | 51,346 | REL-10 | Q2 can't see them (no pair possible) | real edge case | low |
| REL-11 | 84,536 visits have a diagnosis, a procedure and a bill: Q2's base | 84,536 | REL-11 | defines Q2's denominator for "expected if random" | real edge case | low |
| REL-12 | The 1135001+ block also holds 882 ordinary, documented visits | 882 | REL-12 | none: don't exclude the whole block | real edge case | low |
| REL-13 | One of the 262 "duplicate" visits (ENC-11) is not empty: the pair has different discharge dates and outcomes and each has its own diagnoses and bill, so it is two real visits | 1 | REL-13 + detail | Q3: keep both visits; ENC-11's true copies are 261 | real edge case | low |

Risk ranking: the empty visits (REL-03, REL-05, REL-06) are the main relationship risk, because Q1 counts visits
and Q3 counts returns. The 261 copies are clearly not visits. The other 2,545 need a decision: exclude as
"no clinical content", or keep and flag. Q2 has a clean base: visits with both sides, which are always billed too.

## The one real signal in Q2

`diagnosis_procedure_pairs.csv`: on the 84,536 visits with both a diagnosis and a procedure, every
condition-procedure pair occurs close to what random pairing predicts (median 782 visits vs 776 expected). The only
exception is breast cancer (C50.911) with chemotherapy (96413): 1,619 visits against 936 expected, lift 1.729. The
next highest lift is 1.133.

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Visits with no procedure | Consultations; they still have a diagnosis and a bill | REL-10: 51,346 |
| Empty visits as late data still to arrive | They are spread evenly over all 24 months | REL-07; `visit_coverage_by_month.csv` |
| A "duplicate" visit with its own diagnoses and bill | Different discharge date and outcome: a second real visit | REL-13 |

## Late-arriving data

| ID | Finding | Rows | How detected (check ID) | Impact | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| REL-14 | No admission month has more than twice the overall empty-visit rate: empty visits don't pile up at the end of the extract | 0 | REL-14, REL-07 | refresh: no need to reload old months for late diagnoses or bills | clean | low |
| REL-15 | 29,634 procedures (23.4%) are dated after their visit's admission day, up to 25 days after it (99% within 9 days). Discharges likewise come up to 25 days after admission (99% within 14) | 29,634 | REL-15 + detail | refresh: reload at least the last 31 days of admissions plus all open visits | real edge case | medium |
| REL-16 | No diagnosis is dated after its visit's admission day (bills are always dated at admission too, BIL-11) | 0 | REL-16 | diagnoses and bills arrive with the visit | clean | low |
