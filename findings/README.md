# Findings

The data diagnosis (Deliverable 1). One folder per source table, then one per cross-cutting topic.

| Folder | Prefix | What |
| --- | --- | --- |
| specialties/ | SPE | Table profile and checks |
| departments/ | DEP | Table profile and checks |
| providers/ | PRO | Table profile and checks |
| patients/ | PAT | Table profile and checks |
| encounters/ | ENC | Table profile and checks |
| diagnoses/ | DIA | Table profile and checks |
| procedures/ | PRC | Table profile and checks |
| billing/ | BIL | Table profile and checks |
| relationships/ | REL | Orphans, links between tables, empty visits, contradicting dates |
| field_reliability/ | FLD | Can each column be trusted: format, missing, impossible, contradiction, no signal |
| readmission/ | RDM | Holes in the 30-day readmission definition, with counts |
| provider_history/ | PHX | How much provider department history is recoverable vs lost |
| specialty_attribution/ | SPA | Encounter specialty vs provider specialty |
| scaled_data/ | SCL | Whether scale_up.py keeps the defect rates |

Each folder `<area>/` holds:

- `README.md`: the profile. What one row means, row count, key ranges, a column table and value breakdowns,
  with links to the finding IDs. Numbers come from running the SQL, never typed from memory.
- `<area>_profile.sql`: read-only column profile (table folders only).
- `<area>_checks.sql`: read-only checks. Every check returns `check_id | check_description | rows_found`.
- `<area>_findings.md`: one row per finding: ID, finding, rows, how detected (check ID), impact,
  verdict (bug / real edge case / unclear), risk.

Use the same IDs everywhere (findings, memos, ADRs), for example "ENC-12 visits after death".

`run_all_checks.sh` runs every profile and checks file in the order above (tables, relationships, field reliability, topics)
inside the database container and saves each output to `output/<file name without .sql>.txt`.

Ranking by risk across all areas lives in `memos/findings_memo.md`.
