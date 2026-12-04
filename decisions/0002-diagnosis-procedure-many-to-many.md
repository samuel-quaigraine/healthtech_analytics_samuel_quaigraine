# ADR 0002: Diagnosis and procedure many-to-many without double-counting

- Status: accepted
- Date: 2026-12-03
- Answers: DIA-01, DIA-02, DIA-03, DIA-04, DIA-05, DIA-06, DIA-07, PRC-03, FLD-44, FLD-45, FLD-46, PRC-14
- Related: ADR 0001 (fact grain), ADR 0003 (pre-computation)

## Context

Q2 asks which conditions and treatments go together across the network. In the source, a visit can carry several
diagnoses and several procedures, up to 6 diagnoses × 3 procedures, and some visits carry two bills
(`findings/relationships/exports/children_per_visit.csv`). That is a **many-to-many** relationship: one visit has
many diagnoses, one diagnosis appears on many visits, and the same is true of procedures.

Joining diagnoses to procedures on the visit produces one row per diagnosis × procedure combination on that visit.
That is the right raw material for Q2, but it is also a trap:

- **Anything per visit gets multiplied.** A visit with 3 diagnoses and 2 procedures becomes 6 rows; summing its
  charge over those rows counts its money 6 times. At 4× the baseline Q2 join turns 1,022,448 diagnoses and 505,508
  procedures into 948,072 pair rows, about 2.8 million at 12× (`benchmarks/results.md`).
- **Copied rows inflate pairs.** 2,100 diagnosis rows are exact copies of another row (DIA-04); each copy repeats
  all of that diagnosis's pairs on the visit.
- **The same condition has two spellings.** 15,114 codes (6%) are stored without their dot, `I639` for `I63.9`
  (DIA-01), so 37 stored codes cover 20 conditions (DIA-02). The as-is Q2 answer has 555 rows, of which 255 are the
  undotted spellings: 17 conditions appear twice (`baseline/README.md`). Restoring the dot is safe: afterwards each
  code has exactly one description (DIA-03).
- **"Primary diagnosis" isn't one per visit.** 1,515 visits have more than one primary; 362 still do after copies
  are removed (DIA-06, DIA-07).

And one fact changes how the answer must be presented: **conditions and treatments are paired no more often than
chance, except one pair.** Breast cancer (C50.911) + chemotherapy (96413) is on 1,619 visits where random pairing
would give 936, a lift of 1.729 (lift = actual ÷ expected if random). Every other pair sits between 0.86 and 1.13,
including the clinically obvious ones: appendicitis + appendectomy 1.052, delivery + obstetric care 1.007 (FLD-46,
`diagnosis_procedure_pairs.csv`). 90% of appendectomies have no appendicitis on the visit (FLD-44, FLD-45, PRC-14).

## Decision

Keep the fact table at one row per encounter (ADR 0001) and reach diagnoses and procedures through two **bridge
tables** (link tables that list which codes are on which visit):

| Table | One row is | Key |
| --- | --- | --- |
| `dim_diagnosis` | one condition, by its **standard dotted ICD-10 code** (dot after the 3rd character when longer than 3), with its description | diagnosis key |
| `dim_procedure` | one procedure, by its CPT code, with its description | procedure key |
| `bridge_encounter_diagnosis` | one condition on one visit, with `is_primary` and an `implausible_for_patient` flag | primary key (encounter, diagnosis) |
| `bridge_encounter_procedure` | one procedure on one visit | primary key (encounter, procedure) |

Rules:

1. **The dot is restored before loading** (`I639` → `I63.9`, cleaning rule R-02), so each condition has one row in
   `dim_diagnosis` and one name in Q2 (DIA-01..03).
2. **Exact copies are dropped and logged** (R-19). After that, each condition appears at most once per visit
   (DIA-05: no repeats beyond the 2,100 copies), and procedures never repeat on a visit (PRC-03), so the
   **primary keys on the bridges hold**. They are real constraints in the DDL: if a future load ever brings a repeat,
   the load fails loudly instead of quietly double-counting.
3. **Q2 counts distinct visits, never rows.** A pair's count is `count(DISTINCT encounter)` over the visits that have
   both the diagnosis and the procedure. Rows of the pair join are never summed.
4. **Money and visit counts never go through a bridge.** To total anything "for visits with diagnosis X", the query
   filters the fact with `EXISTS` (a yes/no test: does this visit have a row for X in the bridge?) instead of
   joining the bridge into a `SUM`. No revenue is split across diagnoses; if that is ever needed, it gets explicit
   weights that sum to 1 per visit and is labelled "allocated revenue", never "total revenue".
5. **Q2 uses all diagnoses, not only the primary one.** The primary flag is unreliable on 362 visits (DIA-07), and
   choosing one would be a guess (R-20 flags them instead). `is_primary` stays on the bridge for anyone who wants
   it, with that caveat.
6. **Q2 shows the lift next to every count.** The answer table carries, for each pair: visits together, visits with
   the diagnosis, visits with the procedure, the expected count if random, and the lift. That way the reader sees at
   a glance that only breast cancer + chemotherapy beats chance (FLD-46), instead of reading a "top 10 combinations"
   list that is mostly what random pairing produces.
7. Codes that don't fit the patient's sex or age stay unchanged with the `implausible_for_patient` flag (R-21, R-29);
   they are counted, and the flag lets a reader exclude them.

## Alternatives considered

| Alternative | Why rejected | Evidence |
| --- | --- | --- |
| **Fact table at one row per diagnosis × procedure** | Multiplies every per-visit amount by the number of pairs on that visit; Q1 and Q4 would have to undo it in every query | 948,072 pair rows from 554,752 visits at 4× (`benchmarks/results.md`) |
| **Lists of codes stored on the fact row** (an array or JSON column) | Can't be joined to a lookup table, can't carry a primary key against repeats, and every Q2 query would have to unpack the lists first: harder to read and to check | Kimball & Ross, *The Data Warehouse Toolkit*, ch. 2 (multivalued dimensions and bridges) |
| **Count pair rows instead of distinct visits** | The 2,100 copied diagnosis rows (and any future copy) would double their pairs | DIA-04 |
| **Group by the code as stored** | 17 conditions reported twice; 255 of the 555 as-is rows are the undotted spellings | DIA-01, DIA-02, `baseline/README.md` |
| **Primary diagnosis × procedure only** | 362 visits have more than one primary even after copies are removed; picking one is arbitrary | DIA-06, DIA-07 |
| **Weighted bridge** (each diagnosis gets a share of the visit) | Q2 counts visits; there is no amount to share out. Weights would add rules nobody asked for | Kimball & Ross, *The Data Warehouse Toolkit*, ch. 2 (weighted bridges) |
| **Present Q2 as a plain ranking of the most common pairs** | It would present chance co-occurrence as clinical patterns; only one pair is real in this extract | FLD-46, FLD-44, FLD-45 |

## Consequences

- Q2 reads two narrow tables of integer keys instead of the clinical tables with their text codes and descriptions.
  The pairing work itself doesn't go away: each visit's diagnoses still have to meet its procedures. Measured at 12×:
  14.4 s on the bridges alone, so the pair counts are pre-computed (C2, ADR 0003) and Q2 answers in 2.5 ms.
- `dim_diagnosis` has 20 rows, not 37; Q2 returns 300 pairs (20 conditions × 15 procedures), not 555
  (`diagnosis_procedure_pairs.csv`).
- Every rule above is visible in the DDL (primary keys) or in one short load step (the dot fix, the copy drop), and
  every dropped row is logged.
- The same bridges serve future questions such as "visits with diabetes by specialty", without changing the fact.

## What this cannot do

- **Say which diagnosis a procedure treated.** The source has no link between them, only that both were on the same
  visit; and in this extract the treatments mostly don't follow the diagnoses (FLD-44: 90% of appendectomies have no
  appendicitis on the visit).
- **Say what a diagnosis or a procedure cost.** Bills are per visit (ADR 0001).
- **Make the pairs clinically meaningful.** The bridges count correctly; they can't add a relationship the data
  doesn't contain. Whether the extract was synthesised or anonymised in a way that broke these links is a question
  for the source owners (findings memo §6).
- **Fix the primary-diagnosis ambiguity** on 362 visits: it is flagged, not resolved.
