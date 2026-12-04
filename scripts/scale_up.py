"""Grow the clinical sample by a whole factor, keeping its structure and its defect rates.

Usage:
    python scripts/scale_up.py --factor 4 --in source/data --out source/data/scaled/4x

Writes the eight CSVs into <out>/data/, so the delivered source/load.sql (which reads
data/<table>.csv relative to where psql runs) loads them unchanged from <out>/.

How it scales (factor N, copies k = 0 .. N-1; copy 0 is the sample exactly as delivered):
- Same window, more patients. Copy k adds new patients, each with a copy of the original patient's
  visits, diagnoses, procedures and bills on the same dates. No visit is ever added to an existing
  patient, so readmission rates are not inflated.
- Reference tables (specialties, departments, providers) are copied once, unchanged: growth means the
  same providers get busier.
- ID offsets keep every relationship, and every broken one:
    patient IDs                          + k * 1,000,000  (orphan patient IDs 999xxx move with their
                                                           encounters and still match no patient)
    encounter, diagnosis, procedure and
    billing IDs, and every encounter_id  + k * 10,000,000 (orphan billing encounter IDs 2000451-2099463
                                                           still match no encounter)
    provider, department, specialty IDs  unchanged         (orphan provider IDs 9001-9995 still match
                                                           no provider)
- No false duplicates across copies: copy k appends "-k" to the patient's last name (before any trailing
  spaces, keeping the original capitals). Duplicate checks match on name + date of birth, and names repeat
  heavily (56 first names, 50 last names), so shifting birth dates alone could not guarantee no
  cross-copy matches; it would also move birth dates across the defect boundaries (after the end of the
  data, before 1900, after registration). First names, birth dates and every planted duplicate are kept,
  so each defect appears at the same rate per 1,000 rows.
- Rows are streamed table by table; nothing is held in memory.
- No random choice is made: the copies are deterministic, so the same input always gives the same output.
- The script stops if a source ID is already as large as its offset step (copies would collide) or if an
  offset ID would not fit in PostgreSQL's integer type.

Standard library only (csv, argparse, pathlib).
"""

import argparse
import csv
from pathlib import Path

INT_MAX = 2_147_483_647          # PostgreSQL integer
PATIENT_STEP = 1_000_000          # patient ID offset per copy
ROW_STEP = 10_000_000             # encounter / diagnosis / procedure / billing ID offset per copy

REFERENCE_TABLES = ("specialties", "departments", "providers")


def offset_id(value, step, k, column, table):
    """Add k * step to an integer ID (blank stays blank); stop if copies could collide or overflow integer."""
    if value == "":
        return value
    if int(value) >= step:
        raise ValueError(f"{table}.{column} = {value} is not below the offset step {step:,}: copies would collide")
    new = int(value) + k * step
    if new > INT_MAX:
        raise OverflowError(f"{table}.{column} would overflow integer: {new}")
    return str(new)


def suffix_last_name(name, k):
    """Append -k to a last name, before any trailing spaces, keeping its capitals."""
    core = name.rstrip()
    return core + f"-{k}" + name[len(core):]


def copy_table(src, dst, factor, transform, name):
    """Write copy 0 (unchanged) and copies 1..factor-1 (via transform) of one CSV, streaming rows."""
    rows_out = 0
    with dst.open("w", newline="", encoding="utf-8") as out_file:
        writer = None
        for k in range(factor):
            with src.open(newline="", encoding="utf-8") as in_file:
                reader = csv.DictReader(in_file)
                if writer is None:
                    writer = csv.DictWriter(out_file, fieldnames=reader.fieldnames, lineterminator="\n")
                    writer.writeheader()
                for row in reader:
                    writer.writerow(row if k == 0 else transform(row, k))
                    rows_out += 1
    print(f"  {name:<12} {rows_out:>10,} rows")


def patients(row, k):
    row["patient_id"] = offset_id(row["patient_id"], PATIENT_STEP, k, "patient_id", "patients")
    row["last_name"] = suffix_last_name(row["last_name"], k)
    return row


def encounters(row, k):
    row["encounter_id"] = offset_id(row["encounter_id"], ROW_STEP, k, "encounter_id", "encounters")
    row["patient_id"] = offset_id(row["patient_id"], PATIENT_STEP, k, "patient_id", "encounters")
    return row


def child(table, id_column):
    """Transform for a child of encounters: offset its own ID and its encounter_id."""
    def transform(row, k):
        row[id_column] = offset_id(row[id_column], ROW_STEP, k, id_column, table)
        row["encounter_id"] = offset_id(row["encounter_id"], ROW_STEP, k, "encounter_id", table)
        return row
    return transform


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--factor", type=int, default=4, help="whole number of copies (default 4)")
    parser.add_argument("--in", dest="src", type=Path, default=Path("source/data"))
    parser.add_argument("--out", type=Path, default=None,
                        help="output folder; CSVs go to <out>/data/ (default source/data/scaled/<factor>x)")
    args = parser.parse_args()

    if args.factor < 1:
        parser.error("--factor must be a whole number of at least 1")

    out_dir = (args.out or Path(f"source/data/scaled/{args.factor}x")) / "data"
    out_dir.mkdir(parents=True, exist_ok=True)
    print(f"Scaling {args.src} by {args.factor} -> {out_dir}")

    for table in REFERENCE_TABLES:
        copy_table(args.src / f"{table}.csv", out_dir / f"{table}.csv", 1, None, table)

    copy_table(args.src / "patients.csv",   out_dir / "patients.csv",   args.factor, patients, "patients")
    copy_table(args.src / "encounters.csv", out_dir / "encounters.csv", args.factor, encounters, "encounters")
    copy_table(args.src / "diagnoses.csv",  out_dir / "diagnoses.csv",  args.factor, child("diagnoses", "diagnosis_id"), "diagnoses")
    copy_table(args.src / "procedures.csv", out_dir / "procedures.csv", args.factor, child("procedures", "procedure_id"), "procedures")
    copy_table(args.src / "billing.csv",    out_dir / "billing.csv",    args.factor, child("billing", "billing_id"), "billing")
    print("Done.")


if __name__ == "__main__":
    main()
