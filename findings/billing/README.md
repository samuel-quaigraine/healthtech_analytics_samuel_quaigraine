# Profile: billing

One row is one bill for one visit: the amount charged, who pays, how much was received, and a payment status.
There is about one bill per visit.

- Rows: 136,612
- ID range: 8000001 to 8136612, no gaps. The last 420 IDs (8136193–8136612) are copies of earlier bills (BIL-01).
- Visits billed: 136,191 distinct encounter IDs, including 309 that don't exist (BIL-03)
- Bill dates: 2024-09-01 to 2026-08-31, always the visit's admission date (BIL-11)
- Currency: not stated in the extract (an open question; see the findings memo)

## Columns

| Column | Type | Rows | Nulls | Distinct | Repeated | Min | Max | Most common |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| billing_id | integer | 136,612 | 0 | 136,612 | 0 | 8000001 | 8136612 | all unique |
| encounter_id | integer | 136,612 | 0 | 136,191 | 421 | 1000001 | 2099463 | 1000209 (2) |
| charge_amount | numeric | 136,612 | 0 | 85,475 | 51,137 | -23,317.01 | 49,438.13 | 110.91 (11) |
| payer_type | text | 136,612 | 0 | 4 | 136,608 | corporate | self_pay | NHIS (67,940) |
| billed_at | date | 136,612 | 0 | 730 | 135,882 | 2024-09-01 | 2026-08-31 | 2024-12-09 (228) |
| paid_amount | numeric | 136,612 | 0 | 73,374 | 63,238 | 0.00 | 61,269.15 | 0.00 (23,032) |
| payment_status | text | 136,612 | 0 | 4 | 136,608 | outstanding | written_off | paid (54,113) |

## Values

| payer_type | Bills |
| --- | --- |
| NHIS (National Health Insurance Scheme) | 67,940 |
| private_insurance | 23,410 |
| self_pay | 22,921 |
| corporate | 22,341 |

**Status against the money actually received**

| payment_status | Bills | Paid nothing | Paid part | Paid exactly | Paid more |
| --- | --- | --- | --- | --- | --- |
| paid | 54,113 | 9,056 | 27,209 | 17,759 | 98 |
| partially_paid | 27,947 | 4,573 | 14,069 | 8,910 | 398 |
| outstanding | 27,444 | 4,861 | 13,546 | 9,004 | 36 |
| written_off | 27,108 | 4,542 | 13,599 | 8,923 | 45 |

Every status has roughly the same mix (about 17% nothing, 50% part, 33% in full): the status says almost nothing
about the money.

**Charges by visit type** (bills whose visit exists)

| visit_type | Bills | Median charge | Average charge | Total charged | Total paid |
| --- | --- | --- | --- | --- | --- |
| emergency | 28,361 | 1,338.86 | 1,489.03 | 42,230,239.60 | 29,132,801.00 |
| inpatient | 29,300 | 6,237.18 | 7,000.73 | 205,121,288.63 | 142,529,515.39 |
| outpatient | 78,640 | 220.32 | 219.82 | 17,286,501.22 | 11,950,616.26 |

**All bills, before any cleaning:** 265,274,207.01 charged, 183,612,932.65 paid (69.2% collected).

## Things to notice

- **Payment status contradicts the amounts on 81,685 bills (60%)** (BIL-10): 36,256 "paid" but not in full,
  22,583 "outstanding" with money received, 13,878 "partially paid" with nothing or everything paid, 8,968
  "written off" but paid in full (BIL-06 to BIL-09). For Q4, the amounts are the evidence; the status can't be used.
- **420 bills are exact copies** (BIL-01), all in the last 420 bill IDs; 419 of them copy a bill for a real visit.
- **311 bills point to visits that don't exist** (BIL-03), all with IDs 2000451–2099463; together 636,177.56
  charged and nothing paid. One of those IDs, 2073841, has two different bills (BIL-02).
- **141 charges are negative** (BIL-04). They are ordinary bills with the sign flipped, not refunds: 139 stand
  alone on their visit, and without the minus sign their median matches the visit type's normal charge
  (outpatient 206.84 vs 220.50; inpatient 7,243.51 vs 6,245.15).
- 436 bills with a normal charge were paid more than charged (BIL-05); 398 of all overpaid bills are marked
  "partially paid".
- Charges clearly follow visit type: inpatient median 6,237 vs outpatient 220. The amounts are real signal.
- The bill date always equals the admission date (BIL-11), so revenue by bill month = revenue by visit month.
- 2,806 visits have no bill (BIL-12): the same visits as those with no diagnosis (see relationships).

## How to regenerate

```bash
./scripts/psql.sh findings/billing/billing_profile.sql > findings/output/billing_profile.txt
./scripts/psql.sh findings/billing/billing_checks.sql  > findings/output/billing_checks.txt
```
