-- =====================================================================
-- Gold: member dimension with full history (SCD Type 2).
-- One row per member per version. A new version opens when a tracked
-- attribute changes between yearly enrollment files.
-- De-identified: 3-digit ZIP, birth year, death year (no full dates or ZIP).
-- =====================================================================

-- Source: one row per member per year, de-identified attributes only
CREATE TEMPORARY VIEW member_scd_source AS
SELECT
  bene_id,
  enrollment_year,
  year(birth_date)            AS birth_year,
  sex_code,
  state_code,
  left(zip_code, 3)           AS zip3,
  entitlement_reason_curr,
  esrd_indicator,
  death_date IS NOT NULL      AS is_deceased,
  year(death_date)            AS death_year
FROM STREAM(healthcare_dev.silver.beneficiary_year);


-- Target: SCD Type 2 history table
CREATE OR REFRESH STREAMING TABLE healthcare_dev.gold.dim_member_history
COMMENT 'Member dimension, SCD Type 2. One row per member per version; __START_AT and __END_AT are enrollment years. __END_AT is null for the current version. De-identified.';

CREATE FLOW dim_member_scd2
AS AUTO CDC INTO healthcare_dev.gold.dim_member_history
FROM STREAM(member_scd_source)
KEYS (bene_id)
SEQUENCE BY enrollment_year
COLUMNS * EXCEPT (enrollment_year)
STORED AS SCD TYPE 2
TRACK HISTORY ON state_code, zip3, entitlement_reason_curr, esrd_indicator, is_deceased, death_year;