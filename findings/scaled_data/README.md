# Scaled data: does scale_up.py keep the same problems at the same rates?

**Placeholder.** This check runs once `scripts/scale_up.py` exists and the 1× and 3× scaled extracts are loaded.

The brief requires every timing at the scaled size, with the same structure and "the same kinds of problems" as
the sample. That only holds if the scale-up multiplies the defects along with the rows. The plan:

1. Load the scaled extract (`source/data/scaled/`) into the database instead of the sample.
2. Rerun every check: `./findings/run_all_checks.sh`.
3. For each check, compare the **rate per 1,000 rows** of the table it counts (or per 1,000 visits) at 1× sample,
   default scale and 3×. A check passes if its rate stays within a small tolerance, to be set when the script exists
   (for example ±10% of the sample rate, or ±1 per 1,000 for rare problems).
4. Re-run the field reliability tests: the "no signal" verdicts and the positive controls must come out the same.
5. Record one finding per check family (SCL-01, …) in `scaled_data_findings.md`.

Things the scale-up must preserve that a naive copy would break: duplicate copies must stay in their own ID
blocks (PAT-01, ENC-11, BIL-01), orphan IDs must stay outside the valid ranges (ENC-01, ENC-02, BIL-03), the
department column must stay blank before 2025-07-01 (ENC-03), and the 29 single moves must scale to the same
pace of moves (PHX-03).

Findings: see `scaled_data_findings.md` (IDs SCL-nn).
