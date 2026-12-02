-- How much provider department history is recoverable from encounters.department_id?
-- Read-only. Every check returns: check_id | check_description | rows_found
SET search_path TO clinical, public;
-- TODO: coverage by month, providers whose encounter department differs from current, estimated move dates
