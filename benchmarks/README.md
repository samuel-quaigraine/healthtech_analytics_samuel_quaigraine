# Benchmarks

Measurement template: 1 cold run + median of several warm runs, real query
output sent to /dev/null (no count(*) wrapper, no LIMIT), at 1x and 3x scale.
Every result records row counts and the EXPLAIN (ANALYZE, BUFFERS) plan.
