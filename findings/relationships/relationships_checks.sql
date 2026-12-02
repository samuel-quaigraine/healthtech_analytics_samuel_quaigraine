-- Cross-table checks: orphans, duplicates across links, contradicting dates.
-- Read-only. Every check returns: check_id | check_description | rows_found
SET search_path TO clinical, public;
-- TODO: encounters -> patients, providers, departments
-- TODO: diagnoses / procedures / billing -> encounters
-- TODO: visits after death, discharge before admission, overlapping visits
