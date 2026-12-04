# ERD: clinical source schema

The clinical extract exactly as delivered (`source/schema.sql`): 8 tables in schema `clinical`.

**Diagram:** [`source_erd.drawio`](source_erd.drawio) (open in draw.io), with every column's problem and finding ID
written next to it. The design built from it: [`reporting_erd.md`](reporting_erd.md).

**No foreign keys exist** (REL-01): only primary keys. Every line below is a link *implied* by matching column
names, not one the database enforces; that is why orphan rows exist. The labels give the joining column and what
the diagnosis found on that link (`findings/relationships/`, `findings/<table>/`).

```mermaid
erDiagram
    specialties {
        integer specialty_id PK
        text    specialty_name  "clean (SPE-01..06)"
    }
    departments {
        integer department_id PK
        text    department_name "always a specialty name"
        integer hospital_id
        text    hospital_name   "repeated on every row (DEP-08)"
    }
    providers {
        integer provider_id PK
        text    full_name       "all titled Dr. (PRO-11)"
        integer specialty_id    "current only"
        integer department_id   "CURRENT department only: no history (PHX-02)"
        text    npi             "synthetic: 290 fail check digit (PRO-03)"
        boolean active          "inactive providers still see patients (PRO-07, PRO-16)"
        date    hired_at
    }
    patients {
        integer patient_id PK
        text    first_name      "380 badly typed (PAT-03)"
        text    last_name
        date    date_of_birth   "1,715 impossible (PAT-07..09)"
        text    sex             "9 spellings, no signal (FLD-01)"
        text    city
        text    region          "independent of city (FLD-04)"
        date    registered_at
    }
    encounters {
        integer encounter_id PK
        integer patient_id      "95 unknown, IDs 999xxx (ENC-01)"
        integer provider_id     "240 unknown, IDs 9001-9995 (ENC-02)"
        integer department_id   "blank before 2025-07-01 (ENC-03)"
        text    visit_type      "outpatient | inpatient | emergency"
        date    admission_date
        date    discharge_date  "565 open, 180 before admission (ENC-07, ENC-10)"
        text    admission_source "contradicts visit type (FLD-18)"
        text    discharge_disposition "expired unreliable (ENC-24)"
        integer specialty_id    "today's specialty copied onto past visits (PHX-13)"
    }
    diagnoses {
        integer diagnosis_id PK
        integer encounter_id    "1 to 6 per visit"
        text    icd10_code      "15,114 undotted (DIA-01)"
        text    icd10_description
        boolean is_primary      "several per visit on 1,515 (DIA-06)"
        date    diagnosed_at
    }
    procedures {
        integer procedure_id PK
        integer encounter_id
        text    cpt_code        "clean (PRC-01..03)"
        text    cpt_description
        date    performed_at    "up to 25 days after admission (REL-15)"
        integer provider_id     "performer"
    }
    billing {
        integer       billing_id PK
        integer       encounter_id   "311 point to no visit (BIL-03)"
        numeric       charge_amount  "numeric(12,2); 141 negative (BIL-04)"
        text          payer_type
        date          billed_at      "always = admission date (BIL-11)"
        numeric       paid_amount    "numeric(12,2); the real collected amount"
        text          payment_status "contradicts amounts on 60% (BIL-10)"
    }

    specialties ||--o{ providers   : "specialty_id: 0 orphans"
    departments ||--o{ providers   : "department_id (current only): 0 orphans"
    patients    ||--o{ encounters  : "patient_id: 95 orphan rows, 92 IDs 999xxx; 424 duplicate patients"
    providers   ||--o{ encounters  : "provider_id: 240 orphan rows, 218 IDs 9001-9995"
    departments |o--o{ encounters  : "department_id: blank on 57,434 (before 2025-07-01), 0 orphans"
    specialties ||--o{ encounters  : "specialty_id: 0 orphans; differs from provider on 1,397 (SPA-01)"
    encounters  ||--o{ diagnoses   : "encounter_id: 0 orphans; 1-6 per visit; 2,100 duplicate rows"
    encounters  ||--o{ procedures  : "encounter_id: 0 orphans; 0-3 per visit"
    providers   ||--o{ procedures  : "provider_id: 0 orphans; = visit provider where known"
    encounters  |o--o{ billing     : "encounter_id: 311 orphan bills; 420 duplicate bills"
```

## Notes on the links

| Link | Cardinality as found | Problems on the link | Evidence |
| --- | --- | --- | --- |
| patients → encounters | one patient, 0 to 36 visits (avg 3.4) | 95 visits for 92 unknown patients; 424 patients stored twice, whose copies hold 1,584 visits | ENC-01, PAT-01 |
| providers → encounters | one provider, many visits | 240 visits for 218 unknown providers (144 attributable through procedures) | ENC-02, PRC-08 |
| departments → encounters | optional | recorded only from 2025-07-01; the only source of past provider departments | ENC-03, PHX-01 |
| specialties → encounters | one per visit | the visit specialty is the provider's current specialty copied onto past visits, plus 1% noise | PHX-13, SPA-06, SPA-07 |
| encounters → diagnoses | 1 to 6 per visit, or none (2,806 empty visits) | 2,100 exact duplicate rows; 1,515 visits with several primaries | DIA-04, DIA-06, REL-03 |
| encounters → procedures | 0 to 3 per visit | none structural; independent of the diagnoses except breast cancer + chemotherapy | PRC-02, FLD-46 |
| providers → procedures | performer | always the visit's provider where that is known | FLD-42, FLD-43 |
| encounters → billing | about one per visit | 311 bills for visits that don't exist; 420 exact duplicate bills; one visit ID with two different bills | BIL-01..03 |
| departments / providers / specialties | current state only | no history: a provider's past departments must be rebuilt from encounters | PHX-02, PHX-11 |

Visits come in only three shapes (REL-03, REL-10, REL-11): empty (2,806), diagnosis + bill without procedure
(51,346), and all three (84,536). Joining diagnoses and procedures to a visit multiplies its rows, so any count of
visits must use distinct encounter IDs (`findings/relationships/exports/children_per_visit.csv`).
