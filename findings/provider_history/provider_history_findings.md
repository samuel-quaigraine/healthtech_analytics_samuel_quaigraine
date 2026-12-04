# Findings: provider department history

## Recoverable vs lost

| Period | Share of encounters | Recoverable? | Confidence | Evidence |
| --- | --- | --- | --- | --- |
| From 2025-07-01, known providers | 58.5% (81,106) | Yes | High | PHX-01, PHX-03..07, V-18 |
| Before 2025-07-01, 29 movers | 3.8% (5,307) | Partly (old department, assuming one move) | Medium | PHX-07, PHX-10 |
| Before 2025-07-01, other 289 providers | 37.5% (52,035) | No (assumed current, unverifiable) | Low | PHX-02, PHX-04, PHX-09, PHX-11 |
| Unknown providers | 0.2% (240) | No | n/a | PHX-12 |

The four rows add up to all 138,688 visits. PHX-01's 81,254 visits with a recorded department also include
the 148 visits by unknown providers from July 2025, which sit in the last row; the first row counts known
providers only (81,106, check V-18 in `reporting/results/1x/verify_load.txt`).

## Findings

| ID | Finding | Rows | How detected (check ID) | Impact | Verdict | Risk |
| --- | --- | --- | --- | --- | --- | --- |
| PHX-01 | 81,254 visits (58.6%) record their department, all from 2025-07-01, every month 100% | 81,254 | PHX-01 + coverage | the whole evidence base for history | real edge case | low |
| PHX-02 | 57,434 visits (41.4%) before 2025-07-01 record no department, every month 0% | 57,434 | PHX-02 + coverage | **compliance:** where providers worked before July 2025 isn't recorded anywhere | real edge case (documented gap) | high |
| PHX-03 | 29 providers moved department since July 2025 | 29 | PHX-03 | 29 Type 2 histories to backfill | real edge case | medium |
| PHX-04 | 289 providers saw every patient in their current department | 289 | PHX-04 | their history from July 2025 is "current department throughout" | real edge case | low |
| PHX-05 | The movers have 7,387 visits with a recorded department | 7,387 | PHX-05 | the visits the move dates are fitted on | real edge case | low |
| PHX-06 | Only 111 of those visits (1.5%) don't fit one move date per mover; worst case 21 of 291 | 111 | PHX-06 + mover list | high confidence in the fitted dates | real edge case | low |
| PHX-07 | No mover appears in more than two departments: each moved exactly once | 0 | PHX-07 | one closed + one open period per mover | clean | low |
| PHX-08 | 15 of the 29 moves changed specialty (e.g. Neurology → Oncology); 23 changed hospital | 15 | PHX-08 + mover list | moves are not only between hospitals of the same specialty | real edge case | medium |
| PHX-09 | No provider's main visit specialty changes across the upgrade | 0 | PHX-09 | specialty can't reveal moves before July 2025 | real edge case | medium |
| PHX-10 | The movers have 5,307 visits before 2025-07-01, inferable as the old department if they moved only once | 5,307 | PHX-10 | partly recoverable, medium confidence | real edge case | medium |
| PHX-11 | The other providers have 52,035 visits before 2025-07-01 whose department is assumed, not verifiable; an estimated ~21 moves are missing (estimate, from 2.1 moves a month) | 52,035 | PHX-11 + estimate | **compliance:** history before July 2025 is lost for 37.5% of visits | real edge case (lost) | high |
| PHX-12 | 240 visits by unknown providers can't have any history | 240 | PHX-12 | small | real edge case | low |
| PHX-13 | The visit specialty is the provider's **current** specialty written onto past visits: for the 15 specialty-changing movers, 4,737 visits before their move (97.6–99.7% of them) carry the new specialty | 4,737 | PHX-13 + detail | **Q1, Q3, Q4:** these visits are reported under a specialty the provider didn't practise at the time; specialty history is overwritten too | bug | high |

Risk ranking: PHX-02 / PHX-11 (history before July 2025 is lost) is the compliance risk the brief asks about, and
must be stated plainly. PHX-13 is new: the visit specialty, which Q1, Q3 and Q4 group by, is overwritten with the
current specialty, so even "specialty at the time" is wrong for 4,737 visits. It feeds the specialty attribution
decision.
