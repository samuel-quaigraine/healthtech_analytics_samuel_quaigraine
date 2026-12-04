# Provider department history: how much is recoverable?

Compliance requires reports about the past to reflect **where a provider worked at the time**, not where they work
today. The clinical system stores only each provider's **current** department (`providers.department_id`). This
audit measures how much past history can be rebuilt from the extract, and how much is lost. Every number comes
from `provider_history_checks.sql` (PHX-xx).

## The only evidence: the department on each visit

`encounters.department_id` records where a visit took place, but only from **2025-07-01**, when a system upgrade
added the column (PHX-01, PHX-02). Coverage by month is all or nothing: **0% for every month from Sep 2024 to Jun
2025, 100% for every month from Jul 2025 to Aug 2026**. So the evidence covers 81,254 visits (58.6%) and is missing
for 57,434 (41.4%).

## What the evidence shows (July 2025 onwards)

- **289 providers** saw every patient in their current department (PHX-04): no move since July 2025.
- **29 providers moved** (PHX-03), each **exactly once**: no provider appears in more than two departments
  (PHX-07).
- One move date per mover explains almost everything: of the movers' 7,387 recorded visits, only **111 (1.5%)**
  don't fit their best move date (PHX-05, PHX-06). The worst fit is 21 strays out of 291 visits.
- Moves run from 2025-07-15 to 2026-06-30, about 2 a month; 23 of 29 moved to another hospital.
- **15 of the 29 moves changed specialty** (for example Neurology → Oncology) (PHX-08).

### The 29 movers

| Provider | Old department | New (current) department | Estimated move | Visits before / from | Strays |
| --- | --- | --- | --- | --- | --- |
| 3203 | General Surgery (Tema General) | General Surgery (Ridge Memorial) | 2025-07-15 | 8 / 225 | 0 |
| 3002 | Orthopaedics (Korle Teaching) | Orthopaedics (Ridge Memorial) | 2025-07-25 | 12 / 223 | 1 |
| 3225 | Oncology (Korle Teaching) | Oncology (Ridge Memorial) | 2025-07-26 | 19 / 259 | 1 |
| 3302 | General Medicine (Ridge Memorial) | Orthopaedics (Ridge Memorial) | 2025-08-06 | 25 / 231 | 0 |
| 3051 | Neurology (Ridge Memorial) | Oncology (Korle Teaching) | 2025-09-16 | 53 / 234 | 7 |
| 3046 | Oncology (Ridge Memorial) | General Surgery (Korle Teaching) | 2025-09-23 | 62 / 205 | 1 |
| 3198 | General Surgery (Ridge Memorial) | General Surgery (Korle Teaching) | 2025-11-28 | 109 / 179 | 2 |
| 3093 | Psychiatry (Korle Teaching) | Obstetrics and Gynaecology (Tema General) | 2025-12-17 | 98 / 147 | 1 |
| 3163 | Cardiology (Ridge Memorial) | General Medicine (Korle Teaching) | 2025-12-21 | 97 / 145 | 2 |
| 3310 | Pulmonology (Korle Teaching) | Pulmonology (Tema General) | 2026-01-02 | 103 / 149 | 1 |
| 3007 | Psychiatry (Ridge Memorial) | Psychiatry (Korle Teaching) | 2026-01-04 | 95 / 162 | 3 |
| 3259 | Pulmonology (Korle Teaching) | Pulmonology (Ridge Memorial) | 2026-01-28 | 124 / 133 | 2 |
| 3219 | Obstetrics and Gynaecology (Tema General) | Emergency Medicine (Korle Teaching) | 2026-02-03 | 115 / 125 | 1 |
| 3180 | Paediatrics (Ridge Memorial) | Paediatrics (Tema General) | 2026-02-10 | 143 / 134 | 5 |
| 3299 | Obstetrics and Gynaecology (Korle Teaching) | Oncology (Korle Teaching) | 2026-02-15 | 167 / 108 | 14 |
| 3040 | General Medicine (Korle Teaching) | Pulmonology (Korle Teaching) | 2026-02-28 | 135 / 98 | 1 |
| 3018 | Neurology (Korle Teaching) | Cardiology (Ridge Memorial) | 2026-03-21 | 145 / 92 | 1 |
| 3284 | General Medicine (Ridge Memorial) | General Medicine (Tema General) | 2026-04-02 | 174 / 94 | 3 |
| 3160 | Paediatrics (Ridge Memorial) | Pulmonology (Korle Teaching) | 2026-04-16 | 160 / 79 | 3 |
| 3155 | Neurology (Korle Teaching) | General Medicine (Korle Teaching) | 2026-04-26 | 181 / 83 | 8 |
| 3183 | Cardiology (Tema General) | Obstetrics and Gynaecology (Korle Teaching) | 2026-05-08 | 157 / 60 | 1 |
| 3089 | Emergency Medicine (Ridge Memorial) | Emergency Medicine (Korle Teaching) | 2026-05-09 | 182 / 69 | 4 |
| 3164 | General Medicine (Korle Teaching) | General Medicine (Ridge Memorial) | 2026-05-24 | 196 / 64 | 1 |
| 3001 | Oncology (Korle Teaching) | Oncology (Ridge Memorial) | 2026-05-25 | 192 / 69 | 14 |
| 3110 | General Medicine (Ridge Memorial) | General Medicine (Korle Teaching) | 2026-05-30 | 197 / 52 | 5 |
| 3147 | Obstetrics and Gynaecology (Korle Teaching) | Cardiology (Korle Teaching) | 2026-06-01 | 188 / 50 | 3 |
| 3171 | General Surgery (Ridge Memorial) | General Medicine (Ridge Memorial) | 2026-06-02 | 184 / 49 | 3 |
| 3122 | General Surgery (Korle Teaching) | Psychiatry (Ridge Memorial) | 2026-06-04 | 199 / 58 | 2 |
| 3195 | Oncology (Ridge Memorial) | Oncology (Korle Teaching) | 2026-06-30 | 240 / 51 | 21 |

"Visits before / from" count visits with a recorded department, i.e. from July 2025. This list becomes the
backfill for the Type 2 provider dimension: one closed period (old department, until the move date) and one open
period (current department, from the move date) per mover.

## Why specialty can't fill the gap, and what it breaks

A provider's main visit specialty never changes, not even across the upgrade (PHX-09 = 0). That would be fine if
providers kept their specialty when they moved, but 15 moves changed it. For those 15 providers, **97.6–99.7% of the
visits before their move carry the new specialty**, and 0–0.5% the old one: 4,737 visits (PHX-13). The visit's
specialty is the provider's *current* specialty, written onto past visits. So:

- specialty carries no trace of a move, before or after July 2025, and can't recover lost history;
- these 4,737 pre-move visits are reported under a specialty the provider didn't practise at the time, which affects
  Q1, Q3 and Q4 (see the specialty attribution topic).

## What is lost, and why

Before 2025-07-01 nothing in the extract records a department: not the visit, not the provider (current only), not
the specialty (overwritten). A provider who moved before July 2025 looks exactly like one who never moved. Those
moves **can't be detected, counted or dated** from this extract.

**Estimate, not a finding:** if moves happened at the same pace before the upgrade as after (29 in 14 months, about
2.1 a month), about **21 moves** in the 10 months from Sep 2024 to Jun 2025 left no trace. The real number could be
higher or lower; the extract can't tell.

## Recoverable vs lost

| Period | Share of encounters | Recoverable? | Confidence | Evidence |
| --- | --- | --- | --- | --- |
| From 2025-07-01, known providers (81,106 visits) | 58.5% | **Yes**: the department is on every visit; 29 single moves fitted, 289 providers unchanged | **High**: 98.5% of movers' visits fit one move date; non-movers 100% in their current department | PHX-01, PHX-03..07, V-18 |
| Before 2025-07-01, the 29 movers (5,307 visits) | 3.8% | **Partly**: inferred as the old department, assuming no earlier move | **Medium**: rests on the assumption that each mover moved only once | PHX-07, PHX-10 |
| Before 2025-07-01, the other 289 providers (52,035 visits) | 37.5% | **No**: assumed to be the current department, but a move would be invisible | **Low**: unverifiable; about 21 moves are estimated missing | PHX-02, PHX-04, PHX-09, PHX-11 |
| Visits by unknown providers (240, any date; 92 before 2025-07-01) | 0.2% | **No**: the provider isn't in the extract | n/a | PHX-12 |

The four rows add up to all 138,688 visits. PHX-01's 81,254 visits with a recorded department also include
the 148 visits by unknown providers from July 2025, which sit in the last row; the first row counts known
providers only (81,106, check V-18 in `reporting/results/1x/verify_load.txt`).

**Plain answer for the memo:** history is fully recoverable from July 2025 (high confidence), partly recoverable
for the 29 movers before that (medium), and lost for everyone else before July 2025 (about 37.5% of visits). From
now on, the reporting layer tracks every change as it happens (Type 2), so nothing further is lost.

## How to regenerate

```bash
./scripts/psql.sh findings/provider_history/provider_history_checks.sql > findings/output/provider_history_checks.txt
```
