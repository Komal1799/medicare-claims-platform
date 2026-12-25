-- =====================================================================
-- Silver: current version of every claim ("latest version wins").
-- claim_header / claim_line / claim_diagnosis stay append-only: a full history of every
-- version delivered (resends, adjustments). These views keep ONE version per claim.
-- Winner: most recently ingested header (tie-break: source file name).
-- Lines and diagnoses are taken from the SAME source file as the winning header,
-- so versions are never mixed. Production would order by CMS claim version fields.
-- =====================================================================

CREATE OR REFRESH MATERIALIZED VIEW healthcare_dev.silver.claim_header_current
COMMENT 'Current version of each claim: one row per claim_id, latest delivery wins. Gold reads this table.'
AS SELECT * EXCEPT (version_rank)
FROM (
  SELECT
    *,
    ROW_NUMBER() OVER (
      PARTITION BY claim_id
      ORDER BY _ingest_ts DESC, _source_file DESC
    ) AS version_rank
  FROM healthcare_dev.silver.claim_header
)
WHERE version_rank = 1;


CREATE OR REFRESH MATERIALIZED VIEW healthcare_dev.silver.claim_line_current
COMMENT 'Lines of the current version of each claim: only lines from the same source file as the winning header.'
AS SELECT l.*
FROM healthcare_dev.silver.claim_line l
JOIN healthcare_dev.silver.claim_header_current h
  ON  h.claim_id     = l.claim_id
  AND h._source_file = l._source_file;


CREATE OR REFRESH MATERIALIZED VIEW healthcare_dev.silver.claim_diagnosis_current
COMMENT 'Diagnoses of the current version of each claim: only rows from the same source file as the winning header.'
AS SELECT d.*
FROM healthcare_dev.silver.claim_diagnosis d
JOIN healthcare_dev.silver.claim_header_current h
  ON  h.claim_id     = d.claim_id
  AND h._source_file = d._source_file;