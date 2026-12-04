# ERD: reporting star schema (design)

**Diagram:** [`reporting_erd.drawio`](reporting_erd.drawio), page "Star schema (reporting)", with the full column
list, notes and legend; page "Refresh flow" shows how the tables are kept current. Open it in draw.io (desktop app,
[app.diagrams.net](https://app.diagrams.net) or the VS Code "Draw.io Integration" extension). The source schema it
is built from: [`source_erd.drawio`](source_erd.drawio) and [`source_erd.md`](source_erd.md).

This is the design decided in ADRs 0001–0006, as built in `reporting/ddl/` (phase 12). One addition made during the
build: `dim_department.specialty_key`, the specialty of the same name, which the SPA-10 rule reads first.

## In one paragraph

A **star schema**: one central table of events, `fact_encounter`, one row per clinical visit (ADR 0001), surrounded
by small lookup tables ("dimensions") that say who, where, when and what. Diagnoses and procedures, which a visit
can have many of, hang off the fact through two **bridge** tables so they can't multiply the visits or the money
(ADR 0002). The provider dimension keeps **history** (Type 2): one row per provider per period, so past visits are
reported where the provider worked at the time (ADR 0004). Three audit tables record every refresh run and every
row that was rejected, corrected or merged (ADR 0001, ADR 0005).

```mermaid
erDiagram
    dim_date          ||--o{ fact_encounter : "admitted on / discharged on"
    dim_patient       ||--o{ fact_encounter : "patient (duplicates merged)"
    dim_provider      ||--o{ fact_encounter : "provider row valid on the admission date"
    dim_department    ||--o{ fact_encounter : "where the visit took place"
    dim_specialty     ||--o{ fact_encounter : "specialty at the time"
    dim_specialty     ||--o{ dim_department : "the specialty a department practises"
    fact_encounter    ||--o{ bridge_encounter_diagnosis : "conditions on the visit"
    dim_diagnosis     ||--o{ bridge_encounter_diagnosis : ""
    fact_encounter    ||--o{ bridge_encounter_procedure : "procedures on the visit"
    dim_procedure     ||--o{ bridge_encounter_procedure : ""
    refresh_log       ||--o{ fact_encounter : "loaded by run"
    refresh_log       ||--o{ quality_log : "rows rejected / fixed"
    refresh_log       ||--o{ patient_merge_log : "patients merged"

    fact_encounter {
        integer encounter_id PK "one row per visit"
        integer admission_date_key FK
        integer discharge_date_key FK
        integer patient_key FK
        integer provider_key FK
        integer department_key FK
        integer specialty_key FK "SPA-10 rule"
        text    visit_type
        numeric charged_amount "Q4"
        numeric collected_amount "Q4, from paid_amount"
        boolean is_empty_visit "and other quality flags"
    }
    dim_provider {
        integer provider_key PK "one per period"
        integer provider_id
        text    department_name "tracked"
        text    specialty_name "tracked"
        date    valid_from
        date    valid_to
        boolean is_current
        text    history_basis "recorded | inferred | assumed"
    }
    bridge_encounter_diagnosis {
        integer encounter_id PK,FK
        integer diagnosis_key PK,FK
        boolean is_primary
    }
    bridge_encounter_procedure {
        integer encounter_id PK,FK
        integer procedure_key PK,FK
    }
```

## The tables

| Table | One row is | Why it exists | Decision |
| --- | --- | --- | --- |
| `fact_encounter` | one clinical visit (138,427 at 1×: 138,688 less 261 empty copies) | Q1 counts it, Q3 pairs it with the patient's next visit, Q4 sums its money (charged and collected, never payment status) | ADR 0001 |
| `dim_date` | one calendar day | group by month, quarter, year without date arithmetic in every query | ADR 0001 |
| `dim_patient` | one person (424 duplicate copies merged) | correct distinct-patient counts (Q1) and readmissions across copies (Q3); no names | ADR 0001, PAT-01 |
| `dim_provider` | one provider in one period (Type 2) | "where the provider was at the time"; carries the confidence of each period | ADR 0004, PHX-01..13 |
| `dim_department` | one department of one hospital, plus "Not recorded" | where the visit took place (from 2025-07-01); carries the specialty of the same name, the first source of the specialty at the time | ADR 0001, ENC-03, SPA-10 |
| `dim_specialty` | one specialty | Q1, Q3, Q4 group by it, using the specialty at the time | ADR 0001, SPA-10 |
| `dim_diagnosis` | one condition, dotted ICD-10 code (20 rows) | one name per condition in Q2 | ADR 0002, DIA-01 |
| `dim_procedure` | one CPT procedure (15 rows) | Q2 | ADR 0002 |
| `bridge_encounter_diagnosis` | one condition on one visit | links many conditions to many visits without multiplying the fact | ADR 0002, DIA-04 |
| `bridge_encounter_procedure` | one procedure on one visit | as above, for procedures | ADR 0002 |
| `refresh_log` | one refresh run | "data as of" on every report; recovery | ADR 0005 |
| `quality_log` | one rejected, corrected or flagged source row | every cleaning rule (R-01..R-30) leaves a trace | ADR 0001 |
| `patient_merge_log` | one merged duplicate patient | merges can be checked or undone | ADR 0001, PAT-01 |

**Pre-computed tables** (ADR 0003, decided after timing the questions on the tables above: all four missed
2 seconds at 12×). Rebuilt whole from the fact and bridges by every refresh, in the same transaction, and
reconciled with them by checks V-39..V-43:

| Table | One row is | Serves |
| --- | --- | --- |
| `agg_monthly_workload` (C1) | one specialty at the time × visit type × admission month: visits, distinct people, empty visits | Q1 |
| `agg_condition_treatment_pairs` (C2) | one condition × procedure: visits together, visits with each side, base | Q2 |
| `readmission_index_stay` (C3) | one closed, documented inpatient or emergency stay, its next visit already found, a yes/no per hole of the definition | Q3 |
| `agg_monthly_revenue` (C4) | one specialty at the time × admission month: visits billed, bills, charged, collected | Q4 |

## How each question uses the schema

The live queries (`reporting/queries/`) read the pre-computed tables; the versions that compute the same
answers straight from the fact and bridges are kept in `reporting/queries/from_fact/`, and both give byte-identical
answers. The rules below are the same in both.

| Question | Reads | Rule |
| --- | --- | --- |
| Q1 Specialty workload | C1 (built from fact + dim_date) + dim_specialty | visits and `count(DISTINCT patient_key)` by specialty at the time, visit type, month; empty visits as a separate column |
| Q2 Conditions and treatments | C2 (built from the two bridges) + dim_diagnosis + dim_procedure | `count(DISTINCT encounter_id)` per pair, with expected count and lift |
| Q3 Readmissions | C3 (built from the fact: each stay and the patient's next visit) + dim_specialty | the rule and holes in ADR 0006; headline without the death rules, with them alongside |
| Q4 Revenue | C4 (built from fact + dim_date) + dim_specialty + quality_log | `sum(charged_amount)`, `sum(collected_amount)` by specialty at the time and month; orphan bills as a reconciliation line |
