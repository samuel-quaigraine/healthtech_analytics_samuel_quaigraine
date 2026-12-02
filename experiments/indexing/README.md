# Indexing experiment: "just add indexes to the clinical database"

Tests one side of the team split with numbers. A copy of the clinical schema (`clinical_indexed`) gets indexes,
and the four questions are timed against it at 1x and 3x, with the same measurement rules as baseline/.
The real `clinical` schema is never touched.

- indexing_setup.sql: builds clinical_indexed from clinical and adds the indexes
- results/1x/, results/3x/: timings and EXPLAIN (ANALYZE, BUFFERS) plans

TODO: indexes tried, timings vs baseline, what the indexes cost (size, write overhead), conclusion.
