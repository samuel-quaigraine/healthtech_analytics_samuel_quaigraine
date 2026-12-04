# NoSQL memo (Deliverable 3): should HealthTech move to MongoDB?

For Dr. Efua Mensah and the clinical informatics team. Every number cites a finding ID or a results file.
**4× is the scale-up script's default; 12× is three times that default** (554,752 and 1,664,256 visits).

## 1. Recommendation

**Keep the clinical record and the four reports in PostgreSQL. Don't move to MongoDB this year.** The data is a web
of linked records, and every question Dr. Mensah asks cuts across thousands of them. That is the job a relational
database is built for, and the job a document store is weakest at. The slow reports are caused by running
whole-history questions against a database designed for bedside writes, not by PostgreSQL itself; the separate
reporting layer (ADRs 0001–0006) fixes that cause without new products. A document or key-value store **would** fit
a few smaller jobs (section 5), and the conditions that would change this answer are listed in section 7.

## 2. What the data and the questions are like

- **Highly connected.** One visit links a patient, a provider, a specialty, a department, up to 6 diagnoses, up to 3
  procedures and one or two bills (`findings/relationships/exports/children_per_visit.csv`). Diagnoses and procedures
  are linked many-to-many through the visit (ADR 0002).
- **The questions cross records.** None of the four questions is about one patient. Q1 counts every visit, Q2 pairs
  every diagnosis with every procedure on the same visit, Q3 compares each discharge with the same patient's next
  visit, Q4 adds up every bill. And they are a fixed set today plus ad-hoc questions nobody has asked yet ("visits
  with diabetes by specialty", "readmissions excluding emergency stays", ADR 0006).
- **History matters.** Reports about the past must show where a provider worked at the time (ADR 0004).
- **It is not big.** At 12×, about six years of 20% growth, the clinical tables take 700.5 MB plus 179.5 MB of
  primary-key indexes (`experiments/indexing/README.md`). That fits comfortably on one server.

## 3. Why that points to relational storage

The deciding question is **how the data is read and how consistent it must be with other data**, not which product
is more modern (course notes, topic 11).

**A document store keeps each record as one nested document you fetch whole by its ID.** It shines when the work is
"get or save this one record", and nothing else depends on it. It is poor at questions across records that the
designer didn't anticipate, which is the definition of analytics. Applied to HealthTech:

1. **The four questions would still read everything.** The indexing experiment showed that the time goes into
   reading and reshuffling the whole history on every run: PostgreSQL ignored six purpose-built indexes because
   every question needs every row (`experiments/indexing/README.md`). A document store answers "fetch patient X"
   fast; "compare every discharge with the next visit" still means reading every visit, and the 4,556,088 visit
   pairs that Q3 builds and discards at 12× (`benchmarks/results.md`) don't disappear by being stored as documents.
2. **Many-to-many links need joins.** Embedding diagnoses and procedures inside each visit document works for showing
   one visit. Q2 asks the reverse: across all visits, which condition goes with which treatment. At 4× that pairing
   is 948,072 combinations from 554,752 visits (`benchmarks/results.md`). In a document store that work moves into
   the database's aggregation step or into application code; it doesn't get smaller. Document stores avoid joins by
   copying data into each document ("denormalisation"); the reading on NoSQL modelling notes that many-to-many
   relationships are exactly where that stops working and joins come back (Katsov, *NoSQL Data Modeling
   Techniques*, "Application side joins").
3. **Copied data goes stale, and this extract proves it.** Copying the provider's details into every visit is the
   document-store way. The clinical system already does this once: the visit's specialty is a copy of the
   provider's specialty, and it was overwritten with today's value on past visits. 4,737 visits before a move carry
   a specialty the provider didn't practise at the time (PHX-13), plus about 1% noise (SPA-01: 1,397 visits). A
   document design would multiply that problem: every provider, department and specialty copied into every visit,
   each copy to be kept right by hand. The Type 2 history Dr. Mensah needs (ADR 0004) is one dated row per period
   in a relational table, joined at query time.
4. **Rules the database doesn't enforce get broken.** The extract has no foreign keys (rules that stop a record
   pointing at something that doesn't exist), and 646 rows point at nothing: visits for unknown patients and
   providers, bills for visits that don't exist (REL-01, REL-02). Fields without a fixed format drift: sex is stored
   9 different ways (PAT-04), 15,114 diagnosis codes lost their dot (DIA-01). A store without a fixed structure
   ("schemaless") removes the checks that would catch this; the reporting layer adds them (primary keys on the
   bridges, ADR 0002).

**Our design is "query-first" too, but stays relational.** The NoSQL reading's central idea is that relational
design starts from the data ("what answers do I have?") and NoSQL design from the questions ("what questions do I
have?"). The reporting layer's star schema is query-first design inside PostgreSQL: one row per visit shaped for the
four questions, small lookup tables, and stored answers for the four questions, rebuilt every night (ADR 0003). It takes the
useful idea from NoSQL, shaping the data for the questions, while keeping joins for the questions nobody has asked
yet.

**What would have to be true for MongoDB to be right:** the main work would be fetching and saving one patient's
whole record by ID; records would have no fixed shape; almost nothing would be asked across records; and the data
or the write load would outgrow one server. None of that describes the four reports or the clinical record today.

### CAP and consistency: why they don't decide this, and where they would

The **CAP theorem** says that when a database is spread over several machines and the network between them breaks
(a "partition"), it must choose between answering with possibly out-of-date data and not answering at all. It is
often quoted as a reason to choose NoSQL. It doesn't apply here: the reporting layer is **one PostgreSQL server**,
which can't be split from itself, so there is no such trade to make (course notes, topic 12). For the same reason
the everyday version of the trade (PACELC: even without a breakdown, a spread-out database trades speed against
up-to-date answers) doesn't arise either: there are no copies to keep in step. CAP's "consistency" also isn't the
"C" in ACID: CAP's means every reader sees the latest write; ACID's means the database's own rules are never broken
(Vogels, *Eventually Consistent – Revisited*).

Where it **does** bite is in the proposal. A document store spread over several machines is usually run so that a
write is accepted before every copy has it (**eventual consistency**), so a reader may briefly see the old value.
In Vogels' terms, a read is only guaranteed to see the latest write when the number of copies written plus the
number read is larger than the number of copies (W + R > N); the faster settings give that up. For a shopping cart a
moment of stale data is usually fine. **For a clinical record (an allergy, a medication, a discharge) it is a
conversation with a compliance officer.** That is an argument against moving the clinical system, not a concern for
our design.

## 4. What the evidence does and doesn't show

| Claim | Evidence | Strength |
| --- | --- | --- |
| The slow part is whole-history work, not finding rows | indexes unused in all 8 plans; forcing them made 3 of 4 runs slower | measured (`experiments/indexing/README.md`) |
| The questions need joins across many tables and many-to-many links | Q2's 948,072 pair rows at 4×; Q3's 4.6 million discarded pairs at 12× | measured (`benchmarks/results.md`) |
| Copied attributes go stale | 4,737 overwritten specialties | measured (PHX-13) |
| Unenforced links and formats drift | 646 orphan rows; 9 spellings of sex; 15,114 undotted codes | measured (REL-02, PAT-04, DIA-01) |
| The data fits one server at 12× | 700.5 MB of tables | measured |
| The clinical system's write load fits one server | 47,637 rows (10,000 visits with their diagnoses, procedures and bills) inserted in 141.0 ms on a copy at 4× | measured on a copy (`experiments/indexing/README.md`) |
| MongoDB would be slower for the four questions | not measured | **not verified** (section 8) |

## 5. Where a document or key-value store does fit

These are real, if smaller, uses. None needs a new product this year, because PostgreSQL covers each well enough at
HealthTech's size; they are where a non-relational store would earn its place first.

| Workload | Store that suits it | Why it fits | What to do this year |
| --- | --- | --- | --- |
| **Ready-made report results for meetings and dashboards** | key-value (e.g. Redis): one stored answer per key, such as "Q3, as of 2026-12-03" | each answer is small (12 to 864 rows, `benchmarks/results.md`), read many times, and replaced whole after each nightly refresh; nothing else depends on it, and a value up to a day old is already the promise (ADR 0005) | keep it in PostgreSQL as stored summary tables if ADR 0003 needs them |
| **Free-text and irregular clinical documents** (referral letters, intake forms, device readings) | document store | each document is read and written whole, and its fields vary from form to form | none are in the extract; if they arrive, PostgreSQL's `jsonb` column type stores such documents and can still join them to the visit |
| **Audit trail**: who looked at which report or patient, every refresh run, every merged or rejected row | append-only document or log store | records are only ever added, never changed, and are read by time or by ID | the refresh log and rejects tables (ADR 0001, ADR 0005) stay in PostgreSQL at this volume |
| **Dashboard login sessions** | key-value | short-lived, fetched by one key, losing one is harmless | only matters if a web dashboard is built |

## 6. The cost of this recommendation

Staying relational isn't free, and the alternative would carry costs of its own:

- **More tables to own:** a `reporting` schema with a fact table, dimensions, bridges and four stored summaries.
- **A nightly refresh** and a weekly rebuild that someone must watch, with written recovery steps (ADR 0005).
- **Reports up to one day old**, labelled with their "data as of" date.
- **Someone to own it.** The design is written to be understood from an ERD and the ADRs, not run by one analyst,
  but a named owner is still needed.

A move to MongoDB would add a second product to run, migrating the clinical record and its integrations, retraining
the team, and an application-side answer for every join and history rule above, against the "no new products this
year" constraint.

## 7. When to revisit

Revisit this recommendation if any of these becomes true:

1. **The reporting layer misses the 2-second budget at 12×** even after the stored summaries of ADR 0003, or the
   nightly refresh no longer fits its night slot.
2. **Many people read the dashboards at the same time** and the repeated reads start to load the server: that is
   the point to put ready-made results in a key-value cache.
3. **Writes outgrow one server.** Today a batch of 10,000 visits with their diagnoses, procedures and bills takes
   141.0 ms on a copy at 4×; revisit when sustained write volume, measured on the live system, approaches what one
   server can take.
4. **HealthTech runs across several sites that must keep working when the network between them fails**, or
   regulations require patient data to stay in a given region. Then data is spread across machines, partitions
   become real, and the CAP trade must be decided, per type of data.
5. **Large volumes of unstructured data arrive** (notes, scanned forms, device streams) that don't fit a table and
   are read whole.
6. **The product freeze ends** (next fiscal year): review section 5's candidates then.

## 8. What I could not verify

- **MongoDB was not tested.** This memo argues from how the questions read data and from measurements on
  PostgreSQL; there is no MongoDB timing. A fair test would load the 12× data into documents and run Q2 and Q3; it
  wasn't run, because the brief rules out new products this year.
- ~~The reporting layer's own timings don't exist yet.~~ **Measured since this memo was written:** on the reporting
  layer, with the pre-computed tables of ADR 0003, the four questions answer in 4.7 ms, 2.5 ms, 348.8 ms and 86.3 ms
  at 12× (warm medians, `benchmarks/results.md`), so revisit trigger 1 does not apply. The star schema alone was not
  enough (2.9–16.4 s at 12×); pre-computing inside PostgreSQL was, so the relational recommendation stands with
  measurements behind it.
- **The live clinical write load is unknown.** The write figures come from a batch inserted into a copy, not from
  the production system's real traffic.
- **No unstructured clinical documents are in the extract**, so section 5's document-store use is a forecast, not a
  finding.
