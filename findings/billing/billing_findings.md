# Findings: billing

| ID | Finding | Rows | How detected (check ID) | Impact on Q1–Q4 | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| BIL-01 | 420 bills are exact copies of another bill; they are the last 420 bill IDs (8136193–8136612), and 419 copy a bill for a real visit | 420 | BIL-01 + detail | **Q4:** the same money counted twice | bug | medium |
| BIL-02 | One visit ID (2073841, which doesn't exist) has two different bills | 1 | BIL-02 + detail | none beyond BIL-03 | unclear | low |
| BIL-03 | 311 bills point to 309 visit IDs that don't exist, all in 2000451–2099463; 636,177.56 charged, nothing paid | 311 | BIL-03 + detail | **Q4:** no specialty or month to place them; adds to "charged", nothing to "collected" | bug | medium |
| BIL-04 | 141 charges are negative; 125 have a payment, 16 don't, none paid more than the charge without its sign. 139 stand alone on their visit and their size matches normal charges: a flipped sign, not a refund | 141 | BIL-04 + detail | **Q4:** each subtracts a normal bill instead of adding it | bug | medium |
| BIL-05 | 436 bills with a normal charge were paid more than charged (577 including the 141 negative charges) | 436 | BIL-05 + detail | Q4 "collected" slightly above "charged" for these bills | unclear | low |
| BIL-06 | 36,256 bills marked "paid" were not paid in full | 36,256 | BIL-06 | Q4 if revenue is read from the status | bug | medium |
| BIL-07 | 22,583 bills marked "outstanding" have money received | 22,583 | BIL-07 | as BIL-06 | bug | medium |
| BIL-08 | 13,878 bills marked "partially paid" have nothing or everything paid | 13,878 | BIL-08 | as BIL-06 | bug | medium |
| BIL-09 | 8,968 bills marked "written off" were paid in full | 8,968 | BIL-09 | as BIL-06 | bug | medium |
| BIL-10 | Overall, the status contradicts the amounts on 81,685 bills (60%); every status has about the same mix of nothing / part / full payment | 81,685 | BIL-10 + detail | **Q4:** the status can't be used at all; "collected" must come from `paid_amount` | bug | high |
| BIL-11 | Every bill is dated on its visit's admission date | 0 | BIL-11 | none; revenue by bill month = by visit month, which simplifies Q4 | clean | low |
| BIL-12 | 2,806 visits have no bill | 2,806 | BIL-12 | Q4: no revenue for these visits; relationships topic asks why | unclear | medium |
| BIL-13 | No amount, payer, date or status is missing | 0 | BIL-13 | none | clean | low |
| BIL-14 | No payment is negative | 0 | BIL-14 | none | clean | low |
| BIL-15 | Payer type and status always take one of the known values | 0 | BIL-15 | none | clean | low |
| BIL-16 | Neither status nor payer says anything about the money: every status and every payer has about 17% paid nothing, 50% part, 33% in full; the one exception is a cluster of overpaid private-insurance bills marked "partially paid" (see FLD-48 to FLD-50, FLD-53) | 136,160 | FLD-49, FLD-50, FLD-53 | **Q4:** collected revenue must come from `paid_amount`; status and payer carry no collection signal | no signal (unreliable) | high |
| BIL-17 | Charges are real: they follow visit type strongly (V = 0.82; outpatient all under 500, inpatient 60% at 5,000 or more) (see FLD-47) | 136,160 | FLD-47 | **Q4:** charged amounts can be trusted | signal (good) | low |
| BIL-18 | Specialty doesn't move the charge once visit type is known; only Oncology inpatient stays are cheaper (median 4,702 vs about 6,400) (see FLD-54) | 136,160 | FLD-54 | **Q4:** revenue by specialty reflects visit mix and volume, not price | no signal (unreliable), except Oncology inpatient | medium |

Risk ranking: BIL-10 is the main risk because it decides how Q4 must be built (amounts, never status). The copies,
orphans and flipped signs (BIL-01, BIL-03, BIL-04) each distort Q4's totals and need a cleaning rule. Q4 also
needs a decision on what "revenue" means: charged (265.3 million) or collected (183.6 million, 69.2%).

## Looks wrong, but isn't

| What it looks like | Why it's fine | Evidence |
| --- | --- | --- |
| Billed on the admission date even for long stays | The system dates every bill at admission; consistent on 100% of bills | BIL-11: 0 |
| 23,032 bills with nothing paid | Unpaid bills are normal; the amount, not the status, is the evidence | profile |
| Charges that differ hugely between visits | They follow visit type (inpatient median 6,237, outpatient 220): real signal | profile |
