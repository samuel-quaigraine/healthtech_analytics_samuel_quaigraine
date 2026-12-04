# Memo to Dr. Efua Mensah: your reporting system is ready

**From:** the reporting team · **Date:** 4 December 2026 · **Four decisions needed from you:** at the end

**In short:** your four questions now answer in **under half a second**, without touching the clinical system, and
will keep doing so at six years' growth. The data is less "fine" than you were told; the problems that would have
misled you are fixed or flagged. We recommend **neither** adding indexes to the clinical database **nor** moving to
MongoDB: we tested the first, and neither would have solved this.

## What we built, against what you asked for

| You asked for | Result |
| --- | --- |
| Answers fast enough for a meeting | Before: 12 to 72 seconds per question at the larger size. Now: under half a second (slowest 0.35 s). |
| Clinical system never touched | Only read, at night. Nothing in it changed. |
| Still fast as the data grows | Tested at two sizes*: both under half a second. |
| Reports show where doctors worked *at the time* | Built in, and every move is kept from now on. 4.4% of past visits change specialty as a result (Neurology +10%). |
| An honest answer on lost history | Certain from July 2025 (59% of visits); partly rebuilt for 29 doctors who moved (4%); lost for everyone else before July 2025 (37.5%): we assume today's department, and say so. |
| A schedule, and no black box | Updated nightly at 2 am, fully reloaded on Sundays; every report shows "data as of". Explained in diagrams and six written decisions; every step tested. |

\* 4× is the scale-up script's default; 12× is three times that default. In plain terms: about half a million visits
(today's volume) and 1.7 million (about six years at 20% a year).

## What we found

1. **Readmissions are about 22% (21.65%), not 30%.** Read literally, your definition also counts clinic follow-ups,
   planned chemotherapy, duplicate records and visits after a recorded death (25–30%). Every specialty sits between
   21% and 23%. **Oncology looked worst (39%) only because of planned chemotherapy; it is average.**
2. **Each past visit's specialty had been overwritten** with the doctor's current one; our reports use the specialty
   at the time.
3. **"Payment status" contradicts the actual payments on 60% of bills.** Revenue is now taken from amounts charged
   and collected (69% collected).

In the sample we also merged 424 patients registered twice, removed duplicate visits and bills, and set apart 2,806
visits with no diagnosis, treatment or bill. Only one treatment pattern is clearly real (breast cancer with
chemotherapy); the other "top combinations" are what chance produces.

## Recommendations

- **No indexes on the clinical database.** On a copy, the reports ignored them, three of four got slower when forced
  to use them, and every save at the bedside became 2 to 2.5 times slower.
- **No MongoDB.** Your questions compare thousands of linked records, which is what your current system does well
  and a document store does badly. Revisit only if, for example, many sites must keep working while cut off.
- **Use the new system for all four questions**, with the morning check below.

## Beyond the brief: a morning check

At 6:30 every morning a check asks "can today's numbers be trusted?" and emails your team only if not: a failed
update, a hospital gone quiet, figures that don't add up. You hear of a problem before a meeting, not in one. Today
it rightly warns that no new visits have arrived since 31 August.

## What we couldn't verify

Who really died: 9,400 visits in the sample come after a recorded death, so the readmission rate is shown both ways
(21.65% counting them, 20.39% not). Where doctors worked before July 2025. What the visits with no diagnosis,
treatment or bill are. The currency of the bills. MongoDB was not tested: new products are ruled out this year.

## Decisions we need from you

1. Should a clinic appointment within 30 days count as a readmission? (Today: yes, as your definition says.)
2. Should emergency stays start the 30-day clock, like inpatient stays? (Today: no.)
3. Ask the database administrator to set up the read-only login for the nightly update (prepared, one step).
4. Ask the clinical system's owners whether the recorded deaths or the later visits are wrong, and what the empty
   visits are.
