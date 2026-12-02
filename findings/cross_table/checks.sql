-- Cross-table checks: orphans, duplicates across links, contradicting dates.
SET search_path TO clinical, public;
-- TODO: encounters -> patients, providers, departments
-- TODO: diagnoses / procedures / billing -> encounters
-- TODO: visits after death, discharge before admission, overlapping visits
