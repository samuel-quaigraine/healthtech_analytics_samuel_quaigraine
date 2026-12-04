"""Compare every check's rate per 1,000 rows across the 1x, 4x and 12x databases.

Usage:
    python scripts/compare_scaled.py

Reads the outputs written by
    DB=healthtech_<N>x OUT=scaled_data/output/<N>x ./findings/run_all_checks.sh
from findings/scaled_data/output/{1x,4x,12x}/, and writes findings/scaled_data/scaled_comparison.md.

- Every summary row "check_id | check_description | rows_found" is compared as a RATE: rows found per
  1,000 rows of the table the check counts. A check passes if its 4x and 12x rates are within +/-1% of
  the 1x rate (or all three are 0). See TOLERANCE for why 1%.
- Checks that count things scale_up.py does not multiply (providers, departments, specialties, months,
  days, spellings, foreign keys) must keep the same VALUE.
- Checks defined by a raw ID range can't transfer to the offset IDs of the copies; each is marked and
  points to its per-copy replacement in scaled_data_checks.sql (SCL-xx).
- Field reliability signal tests are compared on Cramer's V and the verdict.
- Exits 1 if any check or signal verdict fails, if a check ID appears twice with different results, or if
  a check's table can't be worked out.
Standard library only.
"""

import re
from pathlib import Path

OUT = Path("findings/scaled_data/output")
SCALES = ("1x", "4x", "12x")
# Why 1%: scale_up.py copies every row exactly N times, so a correct scale-up gives every rate exactly
# (deviation 0). The band must still catch the smallest real failure, one copy missing a defect, which
# moves a rate by 1/N: 25% at 4x, about 8.3% at 12x. 1% is well inside that, so such a failure always fails.
TOLERANCE = 0.01

PREFIX_TABLE = {
    "SPE": "specialties", "DEP": "departments", "PRO": "providers", "PAT": "patients",
    "ENC": "encounters", "DIA": "diagnoses", "PRC": "procedures", "BIL": "billing",
    "REL": "encounters", "RDM": "encounters", "PHX": "encounters", "SPA": "encounters",
    "SCL": "encounters",
}

# Checks whose count is measured against a different table than their prefix suggests.
DENOMINATOR = {
    "PRO-12": "encounters",
    "ENC-21": "patients",
    "DIA-06": "encounters", "DIA-07": "encounters", "DIA-08": "encounters", "DIA-11": "encounters",
    "PRC-09": "encounters", "BIL-12": "encounters",
    "REL-15": "procedures", "REL-16": "diagnoses",
    "SCL-01": "patients", "SCL-06": "patients", "SCL-08": "billing",
    "FLD-03": "patients", "FLD-05": "patients", "FLD-06": "encounters",
    "FLD-12": "encounters", "FLD-14": "encounters",
    "FLD-18": "encounters", "FLD-20": "encounters", "FLD-22": "encounters", "FLD-24": "encounters",
    "FLD-26": "encounters",
    "FLD-30": "diagnoses", "FLD-31": "diagnoses", "FLD-33": "diagnoses", "FLD-34": "diagnoses",
    "FLD-37": "encounters", "FLD-38": "diagnoses",
    "FLD-40": "procedures", "FLD-42": "procedures", "FLD-44": "procedures", "FLD-45": "procedures",
    "FLD-48": "billing", "FLD-51": "billing", "FLD-52": "billing",
}

# Checks counting things that are not multiplied: the value itself must stay the same.
FIXED = {
    "DIA-02": "code spellings", "DIA-03": "codes", "DIA-17": "codes", "PRC-01": "codes",
    "REL-01": "foreign keys", "REL-07": "months", "REL-14": "months",
    "PHX-03": "providers", "PHX-04": "providers", "PHX-07": "providers", "PHX-08": "providers",
    "PHX-09": "providers", "SPA-02": "providers", "SPA-04": "months",
    "FLD-08": "providers", "FLD-10": "providers", "FLD-13": "providers", "FLD-28": "codes",
}

# Checks defined by raw ID ranges, which the copy offsets break; replaced per copy in SCL-xx.
ID_RANGE = {
    "PAT-14": "SCL-01", "ENC-20": "SCL-02", "REL-04": "SCL-03", "REL-12": "SCL-04", "ENC-18": "SCL-05",
}

SUMMARY_ROW = re.compile(r"^\s*([A-Z]{3}-\d{2})\s*\|([^|]*)\|\s*(-?\d+)\s*$")
SIGNAL_ROW = re.compile(r"^\s*(FLD-\d{2})\s*\|([^|]*)\|\s*(\d+)\s*\|\s*\d+\s*\|\s*\d+\s*\|\s*[\d.]+\s*\|\s*([\d.]*)\s*\|\s*[\d.]+\s*\|\s*(.+?)\s*$")
COUNT_ROW = re.compile(r"^\s*(specialties|departments|providers|patients|encounters|diagnoses|procedures|billing)\s*\|\s*(\d+)\s*$")


def read_scale(scale):
    """Return (checks, signals, row_counts) parsed from one scale's output folder."""
    checks, signals, counts = {}, {}, {}
    for path in sorted((OUT / scale).glob("*.txt")):
        for line in path.read_text(encoding="utf-8").splitlines():
            if m := SIGNAL_ROW.match(line):
                signals[m.group(1)] = (m.group(2).strip(), m.group(4) or "-", m.group(5))
            elif m := SUMMARY_ROW.match(line):
                row = (m.group(2).strip(), int(m.group(3)))
                if checks.get(m.group(1), row) != row:
                    raise SystemExit(f"ERROR: {m.group(1)} appears twice with different results in {scale} "
                                     f"({checks[m.group(1)]} and {row}); check IDs must be unique")
                checks[m.group(1)] = row
            elif path.name == "scaled_data_checks.txt" and (m := COUNT_ROW.match(line)):
                counts[m.group(1)] = int(m.group(2))
    return checks, signals, counts


def fmt(x):
    return f"{x:,.3f}" if isinstance(x, float) else f"{x:,}"


def main():
    data = {s: read_scale(s) for s in SCALES}
    for s in SCALES:
        if len(data[s][2]) < 8:
            raise SystemExit(f"ERROR: row counts missing for {s}: run the checks for that scale first "
                             f"(findings/scaled_data/output/{s}/scaled_data_checks.txt not found or incomplete)")
    checks_1x = data["1x"][0]
    rows, passed, failed, id_range = [], 0, 0, 0

    for check_id in sorted(checks_1x):
        desc = checks_1x[check_id][0]
        values = [data[s][0].get(check_id, (desc, None))[1] for s in SCALES]
        if None in values:
            rows.append(f"| {check_id} | {desc} | {' | '.join(fmt(v) if v is not None else 'missing' for v in values)} | | | | missing |")
            failed += 1
            continue
        if check_id in ID_RANGE:
            rows.append(f"| {check_id} | {desc} | {' | '.join(fmt(v) for v in values)} | | | | ID range: see {ID_RANGE[check_id]} |")
            id_range += 1
            continue
        if check_id in FIXED:
            ok = values[0] == values[1] == values[2]
            rows.append(f"| {check_id} | {desc} | {' | '.join(fmt(v) for v in values)} | fixed ({FIXED[check_id]}) | | | {'PASS' if ok else 'FAIL'} |")
            passed += ok
            failed += not ok
            continue
        table = DENOMINATOR.get(check_id, PREFIX_TABLE.get(check_id[:3]))
        if table is None:
            raise SystemExit(f"ERROR: no table for {check_id}: add its prefix to PREFIX_TABLE or the check to DENOMINATOR")
        rates = [values[i] * 1000 / data[s][2][table] for i, s in enumerate(SCALES)]
        if rates[0] == 0:
            ok = rates[1] == 0 and rates[2] == 0
        else:
            ok = all(abs(r / rates[0] - 1) <= TOLERANCE for r in rates[1:])
        rows.append(f"| {check_id} | {desc} | {' | '.join(fmt(v) for v in values)} | {table} | "
                    f"{' | '.join(fmt(r) for r in rates[:1])} | {fmt(rates[1])} / {fmt(rates[2])} | {'PASS' if ok else 'FAIL'} |")
        passed += ok
        failed += not ok

    sig_rows = []
    for check_id in sorted(data["1x"][1]):
        pair = data["1x"][1][check_id][0]
        vs = [data[s][1].get(check_id, ("", "missing", "missing")) for s in SCALES]
        same = len({v[2] for v in vs}) == 1
        sig_rows.append(f"| {check_id} | {pair} | {' | '.join(v[1] for v in vs)} | {vs[0][2]} | {'PASS' if same else 'FAIL'} |")

    counts_line = " · ".join(
        f"{s}: " + ", ".join(f"{t} {data[s][2][t]:,}" for t in ("patients", "encounters", "diagnoses", "procedures", "billing"))
        for s in SCALES)

    reference_line = ", ".join(f"{data['1x'][2][t]:,} {t}" for t in ("specialties", "departments", "providers"))

    md = [
        "# Scaled comparison: rates per 1,000 rows at 1x, 4x and 12x",
        "",
        "Generated by `scripts/compare_scaled.py` from `findings/scaled_data/output/{1x,4x,12x}/`. "
        "4x is the scale-up script's default; 12x is three times that default.",
        "",
        f"Row counts: {counts_line}. Reference tables ({reference_line}) are not multiplied.",
        "",
        f"**Result: {passed} PASS, {failed} FAIL, {id_range} ID-range checks replaced by per-copy versions (SCL-01..05).**",
        "",
        "A rate check passes if the 4x and 12x rates are within ±1% of the 1x rate (or all are 0); a fixed check "
        "passes if the value is identical at every scale.",
        "",
        "## Checks",
        "",
        "| Check | Description | 1x | 4x | 12x | Per 1,000 rows of | 1x rate | 4x / 12x rate | Result |",
        "| --- | --- | --- | --- | --- | --- | --- | --- | --- |",
        *rows,
        "",
        "## Field reliability signal tests (Cramér's V and verdict)",
        "",
        "| Check | Pair | V at 1x | V at 4x | V at 12x | Verdict | Same verdict |",
        "| --- | --- | --- | --- | --- | --- | --- |",
        *sig_rows,
        "",
    ]
    target = Path("findings/scaled_data/scaled_comparison.md")
    target.write_text("\n".join(md), encoding="utf-8")
    sig_passed = sum(r.endswith("| PASS |") for r in sig_rows)
    print(f"{passed} PASS, {failed} FAIL, {id_range} ID-range (replaced); "
          f"{sig_passed}/{len(sig_rows)} signal verdicts unchanged -> {target}")
    if failed or sig_passed != len(sig_rows):
        raise SystemExit("ERROR: at least one check or signal verdict differs between scales; see the report")


if __name__ == "__main__":
    main()
