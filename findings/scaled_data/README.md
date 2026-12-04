# Scaled data: does scale_up.py keep the same problems at the same rates?

Every timing in this project is measured on scaled data, so the scaled extracts must carry the same kinds of
problems, at the same rates, as the delivered sample. This area proves that they do.

## Dataset sizes (decision)

Sizes are named as multiples of the delivered sample. **4× is the scale-up script's default; 12× is three times
that default** (the brief's "default factor" and "3×").

| Name | What | Encounters | Database |
| --- | --- | --- | --- |
| **1×** | the delivered CSVs (`source/data/`) | 138,688 | `healthtech_1x` (and the original `healthtech`) |
| **4×** | `scale_up.py` default (`source/data/scaled/4x/`) | 554,752 (the brief's "about half a million") | `healthtech_4x` |
| **12×** | three times the default (`source/data/scaled/12x/`) | 1,664,256 (about six years of 20% growth) | `healthtech_12x` |

Finding counts in this repository are at 1× unless labelled. Every timing is labelled 4× or 12× with its exact row counts.

## How the data is scaled (`scripts/scale_up.py`)

```bash
python scripts/scale_up.py --factor 4  --in source/data --out source/data/scaled/4x
python scripts/scale_up.py --factor 12 --in source/data --out source/data/scaled/12x
```

Standard library only; rows are streamed; output is deterministic (no random choices).

- **Same window, more patients.** Copy 0 is the sample exactly as delivered (checked byte for byte). Copy k
  (k = 1 … factor − 1) adds a new set of patients, each with a copy of the original patient's visits, diagnoses,
  procedures and bills **on the same dates**. No visit is ever added to an existing patient, so readmission rates
  are not inflated.
- **Reference tables are not multiplied.** The 12 specialties, 33 departments and 318 providers stay as they are:
  growth means the same providers get busier. Checks that count providers therefore keep the same value at every
  scale (shown as "fixed" in the comparison).
- **ID offsets keep every link, and every broken link.** Patient IDs + k × 1,000,000; encounter, diagnosis,
  procedure and billing IDs (and every `encounter_id`) + k × 10,000,000; provider, department and specialty IDs
  unchanged. So the orphan patient IDs (999xxx), orphan billing encounter IDs (2000451–2099463) and orphan provider
  IDs (9001–9995) still match nothing (SCL-07, SCL-08 = 0). The largest ID at 12× is 118,136,612, far below
  the integer limit (2,147,483,647); the script checks every ID.
- **No false duplicates across copies.** Copy k appends `-k` to the patient's last name, before any trailing spaces
  and keeping the original capitals. For example, an illustrative `DOE ` becomes `DOE-1 `. Two choices differ from
  the original plan, which was to shift birth dates:
  - Names repeat heavily (56 first names, 50 last names), so a shifted birth date could still land on the
    birth date of a same-named patient in another copy, which would inflate the name + birth date check (PAT-02). A name suffix makes a cross-copy match impossible (SCL-06 = 0).
  - Shifting birth dates would also move them across the defect boundaries (after the end of the data, before
    1900, after registration). Keeping birth dates keeps those defects at exactly the same rate.
  First names (used by the sex tests) and every planted duplicate are untouched: a duplicate in the 740001+ block
  stays a duplicate of its own copy's original.
- **Where the files go.** `--out source/data/scaled/4x` writes the CSVs to `source/data/scaled/4x/data/`, so the
  delivered `source/load.sql`, which reads `data/<table>.csv`, runs unchanged from `source/data/scaled/4x/`.
  `source/data/scaled/` is gitignored (the `data/` rule).

## Loading

```bash
./scripts/load_extract.sh --scale 1    # healthtech_1x  from source/data
./scripts/load_extract.sh --scale 4    # healthtech_4x  from source/data/scaled/4x
./scripts/load_extract.sh --scale 12   # healthtech_12x from source/data/scaled/12x
```

Each database gets the unmodified `clinical` schema from `source/schema.sql`. `load_extract.sh` stops unless every
table matches its CSV, and the scaled CSVs match the sample times the factor (reference tables unchanged). The row
counts below are in `findings/scaled_data/output/<scale>/scaled_data_checks.txt`:

| Scale | Patients | Encounters | Diagnoses | Procedures | Bills | Load time | Database size |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1× | 40,520 | 138,688 | 255,612 | 126,377 | 136,612 | 5 s | 88 MB |
| 4× | 162,080 | 554,752 | 1,022,448 | 505,508 | 546,448 | 21 s | 319 MB |
| 12× | 486,240 | 1,664,256 | 3,067,344 | 1,516,524 | 1,639,344 | 51 s | 936 MB |

Load time = schema + `\copy` + `ANALYZE`, on the 1 CPU / 1 GB container, as printed by `load_extract.sh` at the
end of each load (single runs; the console output was not saved, so treat these times as indicative and rerun the commands
above to reproduce them).
Generating the CSVs took about 21 s (4×) and 71 s (12×), timed the same way (indicative).

## The comparison

Every check file was rerun against `healthtech_1x`, `healthtech_4x` and `healthtech_12x`, and each check's
**rate per 1,000 rows** of the table it counts was compared (`scripts/compare_scaled.py`, full table in
[`scaled_comparison.md`](scaled_comparison.md)):

| Result | Checks |
| --- | --- |
| Rate within ±1% at 4× and 12× | **180 PASS** (every one exactly equal, deviation 0.0) |
| Fixed count (providers, months, days, spellings, foreign keys) identical at every scale | **19 PASS** |
| FAIL | **0** |
| Defined by a raw ID range, replaced by a per-copy version | 5 (all per-copy versions PASS) |
| Field reliability signal tests: same Cramér's V and verdict at every scale | **27 / 27** |

A few examples (count at 1× / 4× / 12×, rate per 1,000 rows):

| Check | 1× | 4× | 12× | Rate |
| --- | --- | --- | --- | --- |
| ENC-12 visits after recorded death | 9,400 | 37,600 | 112,800 | 67.778 per 1,000 visits |
| PAT-01 duplicate patients | 424 | 1,696 | 5,088 | 10.464 per 1,000 patients |
| BIL-10 status contradicts amounts | 81,685 | 326,740 | 980,220 | 597.934 per 1,000 bills |
| RDM-01 naive readmissions | 33,463 | 133,852 | 401,556 | 241.283 per 1,000 visits |
| PHX-03 movers (providers, not multiplied) | 29 | 29 | 29 | fixed |

### Checks that don't scale, and why

Five checks define "the bad block" by a raw ID range, which the copies' ID offsets break: every copied patient ID
is over 1,000,000, so `patient_id >= 740001` counts every copy. They are replaced by per-copy versions in
`scaled_data_checks.sql`, which all scale exactly:

| Check | What breaks | Per-copy replacement | 1× / 4× / 12× |
| --- | --- | --- | --- |
| PAT-14 patients in the 740001+ block | every copied ID passes `>= 740001` | SCL-01 (`patient_id % 1,000,000`) | 520 / 2,080 / 6,240 |
| ENC-20 visits in the 1135001+ block | as above | SCL-02 | 3,688 / 14,752 / 44,256 |
| REL-04 empty visits outside the block | (stays 0 by luck, not by design) | SCL-03 | 0 / 0 / 0 |
| REL-12 documented visits in the block | as PAT-14 | SCL-04 | 882 / 3,528 / 10,584 |
| ENC-18 gaps in the encounter ID sequence | counts the 10-million gaps between copies (29.6 million at 4×) | SCL-05 (gaps within each copy) | 39 / 156 / 468 |

And the scale-up created no artefacts: no cross-copy name + birth date matches (SCL-06), no orphan ID landing in a
valid range (SCL-07, SCL-08), no visit attached to another copy's patient (SCL-09): all 0 at every scale.

### What the test does and doesn't prove

Rates are exactly equal, not just within tolerance, because copies 1 and up are **clones** of the sample with new
IDs and suffixed surnames. So the test proves the scale-up **carried every defect at its exact rate and introduced
none of its own**. It does not add variety: each scaled table has the 1× value distributions repeated. For timings
that is realistic in volume (more patients, the same 318 providers busier, more visits per day), but it doesn't
simulate new kinds of patients or new defects.

### Running the checks at scale

Running all 27 check files with `findings/run_all_checks.sh` took **104 s at 1×, 594 s at 4× and 2,784 s (46 minutes)
at 12×** (single wall-clock runs, not saved, so indicative): 12× the data took about 27× as long. Two problems surfaced and were fixed along the way:
- `encounters_checks.sql` listed missing encounter IDs by walking the whole ID range, about 110 million numbers at
  12×. It now walks each block of 10 million separately; the 1× output is unchanged.
- At 4× the diagnoses checks failed with "could not resize shared memory segment … No space left on device":
  Docker gives a container only 64 MB of `/dev/shm`, too little for PostgreSQL's default parallel query workers on
  a million-row sort. `docker-compose.yml` now sets `shm_size: 512m`, what a normal 1 GB Linux machine has (half its
  RAM). It is a container resource, not a PostgreSQL setting: the server still runs on default settings, 1 CPU and
  1 GB.

## How to regenerate

```bash
for s in 1 4 12; do
  DB=healthtech_${s}x OUT=scaled_data/output/${s}x ./findings/run_all_checks.sh
done
python scripts/compare_scaled.py          # writes findings/scaled_data/scaled_comparison.md
```
