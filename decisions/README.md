# Decisions (Architecture Decision Records)

An ADR records one design decision: the problem (Context), what was decided (Decision), what else was considered
and why it lost (Alternatives considered), what follows from it (Consequences), and its limits (What this cannot
do). Every claim cites a finding ID from `findings/` or a result from `benchmarks/` and `experiments/`.

| ADR | Decision in one line | Main findings answered | Status |
| --- | --- | --- | --- |
| [0001](0001-fact-table-grain.md) | One row per clinical encounter; specialty at the time (SPA-10 rule); revenue as charged and collected, never payment status; 261 empty copies removed, 2,545 empty visits flagged, 424 duplicate patients merged | SPA-10, PHX-13, BIL-10, REL-03, ENC-11, PAT-01 | accepted |
| [0002](0002-diagnosis-procedure-many-to-many.md) | Bridge tables for diagnoses and procedures; Q2 counts distinct visits; ICD-10 dot restored; lift shown with every pair because only one pair beats chance | DIA-01, DIA-04, DIA-05, FLD-46 | accepted |
| [0003](0003-pre-computation.md) | All four questions pre-computed (C1–C4), because on the star schema alone all four missed 2 s at 12×; rebuilt by every refresh, reconciled, identical answers; now 2.5–349 ms at 12× | baseline and reporting timings, indexing experiment | accepted (decided after timing) |
| [0004](0004-provider-department-history.md) | Type 2 provider dimension; 29 movers backfilled from the visits; every period labelled recorded / inferred / assumed; nightly change check | PHX-01..13, SPA-10 | accepted |
| [0005](0005-refresh-and-concurrency.md) | Nightly reload of the last 31 days plus open visits, weekly full rebuild; delete-and-insert in one transaction; advisory lock; read-only access to clinical | REL-15, REL-16, ENC-07 | accepted; built and tested (phase 13) |
| [0006](0006-readmission-definition.md) | Inpatient index stays, next real visit within 0–30 days, discharging specialty at the time; headline 21.60% without the death rules, 20.35% with them (21.65% / 20.39% as built, difference reconciled) | RDM-01..19, ENC-24 | accepted (two choices left to Dr. Mensah) |

The ADRs were written before the reporting layer was built (work plan, phase 3). ADR 0003 was the exception: it
stayed "proposed" until the reporting layer had been timed (phase 14), because what is worth pre-computing depends
on those timings.
