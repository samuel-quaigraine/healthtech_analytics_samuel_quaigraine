# Findings

One folder per source table. Each holds:

- checks.sql: read-only queries that detect each problem and count the rows hit
- findings.md: what was found, how it was detected, impact, and a verdict
  (bug, real edge case, or unclear)

cross_table/ holds checks that span tables (orphans, duplicates across links,
dates that contradict each other). run_all_checks.sh runs every checks.sql and
saves the output to findings/output/.

Ranking by risk lives in memos/findings_memo.md.
