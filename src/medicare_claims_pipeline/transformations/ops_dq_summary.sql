-- =====================================================================
-- Ops: data quality summary. One row per rule and failure reason,
-- with records checked, records failed, pass rate, money at risk,
-- and the action gold takes. Feeds the data quality dashboard.
-- Totals use the _current claim tables, so pass rates reflect one version per claim.
-- =====================================================================

CREATE OR REFRESH MATERIALIZED VIEW healthcare_dev.ops.dq_rule_summary
COMMENT 'Cross-table data quality results, one row per rule and failure reason. Recomputed every pipeline run.'
AS
WITH failures AS (
  SELECT 'rx_outside_partd_coverage'       AS rule_name,
         'silver.rx_event'                 AS checked_table,
         'exclude_from_spend'              AS gold_action,
         failure_reason,
         COUNT(*)                          AS records_failed,
         CAST(SUM(plan_paid_amt) AS DECIMAL(18,2)) AS amount_at_risk
  FROM healthcare_dev.silver.rx_event_quarantine
  GROUP BY failure_reason

  UNION ALL
  SELECT 'claim_outside_entitlement', 'silver.claim_header', 'exclude_from_spend',
         failure_reason, COUNT(*), CAST(SUM(medicare_paid_amt) AS DECIMAL(18,2))
  FROM healthcare_dev.silver.claim_header_quarantine
  GROUP BY failure_reason

  UNION ALL
  SELECT 'dx_code_not_billable', 'silver.claim_diagnosis', 'keep_and_flag',
         failure_reason, COUNT(*), CAST(NULL AS DECIMAL(18,2))
  FROM healthcare_dev.silver.claim_diagnosis_quarantine
  GROUP BY failure_reason
),
totals AS (
  SELECT 'silver.rx_event'        AS checked_table, COUNT(*) AS records_checked FROM healthcare_dev.silver.rx_event
  UNION ALL
  SELECT 'silver.claim_header',                     COUNT(*)                    FROM healthcare_dev.silver.claim_header_current
  UNION ALL
  SELECT 'silver.claim_diagnosis',                  COUNT(*)                    FROM healthcare_dev.silver.claim_diagnosis_current
)
SELECT
  f.rule_name,
  f.failure_reason,
  f.checked_table,
  f.gold_action,
  t.records_checked,
  f.records_failed,
  FLOOR(100000.0 * (1 - f.records_failed / t.records_checked)) / 1000  AS pass_rate_pct,
  f.amount_at_risk,
  current_timestamp()                                           AS computed_at
FROM failures f
JOIN totals t ON t.checked_table = f.checked_table;