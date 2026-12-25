-- =====================================================================
-- Data quality: cross-table rules and quarantine tables.
-- Silver tables stay complete; quarantine tables list failing records
-- with the rule and reason. Gold decides per rule: exclude or flag.
-- Materialized views, because the result depends on joins and must
-- reflect the current state of both tables.
-- Claim rules read the _current tables (one version per claim), so resends and
-- adjustments are never checked or counted twice.
-- =====================================================================

-- Rule: rx_outside_partd_coverage
-- A Part D fill should only occur in a month where the member has a Part D contract.
CREATE OR REFRESH MATERIALIZED VIEW healthcare_dev.silver.rx_event_quarantine
COMMENT 'Part D fills that fail cross-table quality rules. Excluded from drug spend in gold; kept here for review.'
AS SELECT
  r.pde_id,
  r.bene_id,
  r.service_date,
  r.plan_contract_id,
  r.plan_paid_amt,
  r.total_cost_amt,
  'rx_outside_partd_coverage'                                  AS failed_rule,
  CASE WHEN m.bene_id IS NULL
       THEN 'No enrollment record for the fill month'
       ELSE 'Enrolled, but no Part D contract in the fill month'
  END                                                          AS failure_reason,
  r._source_file
FROM healthcare_dev.silver.rx_event r
LEFT JOIN healthcare_dev.silver.beneficiary_month m
  ON  m.bene_id         = r.bene_id
  AND m.enrollment_year = year(r.service_date)
  AND m.month           = month(r.service_date)
WHERE m.bene_id IS NULL
   OR NOT m.has_part_d;


-- Rule: claim_outside_entitlement
-- A claim should start in a month where the member has the Medicare part that pays for it:
-- Part A for inpatient/SNF/hospice, Part B for carrier/outpatient/DME, either for home health.
CREATE OR REFRESH MATERIALIZED VIEW healthcare_dev.silver.claim_header_quarantine
COMMENT 'Claims that fail cross-table quality rules. Excluded from medical spend in gold; kept here for review.'
AS
WITH checked AS (
  SELECT
    h.claim_id, h.bene_id, h.claim_type, h.claim_from_date, h.medicare_paid_amt, h._source_file,
    m.bene_id AS enrolled_bene_id,
    m.has_part_a,
    m.has_part_b,
    CASE WHEN h.claim_type IN ('inpatient', 'snf', 'hospice')   THEN 'A'
         WHEN h.claim_type IN ('carrier', 'outpatient', 'dme')  THEN 'B'
         ELSE 'A_or_B' END                                       AS required_part
  FROM healthcare_dev.silver.claim_header_current h
  LEFT JOIN healthcare_dev.silver.beneficiary_month m
    ON  m.bene_id         = h.bene_id
    AND m.enrollment_year = year(h.claim_from_date)
    AND m.month           = month(h.claim_from_date)
)
SELECT
  claim_id, bene_id, claim_type, claim_from_date, medicare_paid_amt, required_part,
  'claim_outside_entitlement'                                    AS failed_rule,
  CASE WHEN enrolled_bene_id IS NULL THEN 'No enrollment record for the claim start month'
       WHEN required_part = 'A'      THEN 'No Part A in the claim start month'
       WHEN required_part = 'B'      THEN 'No Part B in the claim start month'
       ELSE 'No Part A or Part B in the claim start month'
  END                                                            AS failure_reason,
  _source_file
FROM checked
WHERE enrolled_bene_id IS NULL
   OR (required_part = 'A'      AND NOT has_part_a)
   OR (required_part = 'B'      AND NOT has_part_b)
   OR (required_part = 'A_or_B' AND NOT (has_part_a OR has_part_b));


-- Rule: dx_code_not_billable
-- Each claim diagnosis should be a billable FY2023 ICD-10-CM code.
-- Claims are KEPT; this table labels each problem code by type so gold can handle it.
CREATE OR REFRESH MATERIALIZED VIEW healthcare_dev.silver.claim_diagnosis_quarantine
COMMENT 'Claim diagnoses whose code is not a billable FY2023 ICD-10-CM code, labeled by issue type. Claims are kept in gold; this drives how each code is handled.'
AS
WITH codes AS (
  SELECT DISTINCT diagnosis_code
  FROM healthcare_dev.silver.claim_diagnosis_current
),
ref AS (
  SELECT icd10cm_code, is_billable
  FROM healthcare_dev.silver.ref_icd10cm
  WHERE code_set_version = 'fy2023'
),
seven_char_prefixes AS (
  -- 6-character prefixes of billable 7-character codes, e.g. S069X0 from S069X0A
  SELECT DISTINCT left(icd10cm_code, 6) AS prefix6
  FROM ref
  WHERE is_billable AND length(icd10cm_code) = 7
),
classified AS (
  SELECT
    c.diagnosis_code,
    CASE
      WHEN c.diagnosis_code RLIKE '^[0-9]'
        THEN 'procedure_code_in_dx'
      WHEN (r.icd10cm_code IS NULL OR NOT r.is_billable)
           AND length(c.diagnosis_code) = 6 AND p.prefix6 IS NOT NULL
        THEN 'missing_7th_character'
      WHEN r.icd10cm_code IS NOT NULL AND NOT r.is_billable
        THEN 'header_code'
      WHEN r.icd10cm_code IS NULL
        THEN 'not_in_code_set'
    END AS issue
  FROM codes c
  LEFT JOIN ref r                  ON r.icd10cm_code = c.diagnosis_code
  LEFT JOIN seven_char_prefixes p  ON p.prefix6      = c.diagnosis_code
)
SELECT
  d.claim_id, d.claim_type, d.bene_id, d.service_year,
  d.diagnosis_position, d.diagnosis_code, d.is_principal,
  'dx_code_not_billable'  AS failed_rule,
  k.issue                 AS failure_reason,
  d._source_file
FROM healthcare_dev.silver.claim_diagnosis_current d
JOIN classified k ON k.diagnosis_code = d.diagnosis_code
WHERE k.issue IS NOT NULL;