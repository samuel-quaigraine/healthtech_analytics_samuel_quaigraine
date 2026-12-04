# Memo to Dr. Efua Mensah: your reporting system is ready

**From:** the reporting team · **Date:** 4 December 2026 · **Four decisions needed from you:** at the end

**In short:** your four questions now answer in **under half a second**, without touching the clinical system, even
after six years' growth. Data problems that would have misled you are fixed or flagged. We recommend **neither**
speeding up the clinical database itself **nor** moving to MongoDB.

## What we built, against what you asked for

| You asked for | Result |
| --- | --- |
| Answers fast enough for a meeting | Before: 12 to 72 seconds. Now: under half a second. |
| Clinical system never touched | Only read, never changed: a nightly update and a 6:30 check. |
| Still fast as data grows | Tested at today's volume and at six years ahead (1.7 million visits). |
| Where doctors worked *at the time* | Built in; every move is kept from now on. |
| Honest answer on lost history | From July 2025: known, high confidence (58.5% of visits). Before it: rebuilt for 29 doctors who moved, medium confidence (4%); assumed for everyone else, low confidence (37.5%), and labelled. |
| Schedule, no black box | Nightly at 2 am, full reload on Sundays. Six written decisions explain every step. |

## What we found

1. **Readmissions are about 22% (21.65%), not 30%.** Read literally, your definition gives 24% of all discharges and
   30% of inpatient stays, because it counts planned chemotherapy, duplicate records and visits after a recorded
   death. Every specialty sits at 21–23%. **Oncology looked worst (39%) only because of planned chemotherapy.**
   Leadership should hear "22%, not 30%" before the penalty year.
2. **Past visits carried the doctor's current specialty**, not the one at the time. Fixed: 4.4% of visits move.
3. **"Payment status" contradicts the money on 60% of bills.** Revenue now uses amounts charged and collected.

We also merged 424 patients registered twice and set apart 2,806 visits with no diagnosis, treatment or bill.

## Recommendations

- **No indexes (look-up lists) on the clinical database.** On a copy, the reports ignored them and every bedside
  save became about twice as slow.
- **No MongoDB.** Your questions link thousands of records, which your current database does well and MongoDB badly.
- **Use the new system**, and look at the morning check before quoting a number.

## Beyond the brief: a morning check

At 6:30 a check asks "can today's numbers be trusted?" and emails your team only if not. Today it rightly warns that
no visits have arrived since 31 August, where the sample ends.

## What we couldn't verify

Who really died (so readmissions are shown both ways: 21.65% and 20.39%), where doctors worked before July 2025,
what the empty visits are, and the bills' currency. MongoDB itself was not tested.

## Decisions we need from you

1. Before the penalty year: should a clinic appointment within 30 days count as a readmission? (Today: yes.)
2. Before the penalty year: should emergency stays start the 30-day clock? (Today: no.)
3. Ask the database administrator to run the prepared read-only login script
   (`reporting/refresh/dba_readonly_role.sql`).
4. Ask the clinical system's owners whether the recorded deaths or the later visits are wrong, and what the empty
   visits are.

Evidence for every figure: `memos/findings_memo.md`, `decisions/`, `benchmarks/results.md`.
