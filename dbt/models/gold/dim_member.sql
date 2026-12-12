-- Member dimension (SCD Type 2), built on the Lakeflow AUTO CDC history table.
-- One row per member per version. member_key identifies a version, not a person.
-- Versions are valid from valid_from_year up to (not including) valid_to_year.

select
    md5(concat_ws('|', bene_id, cast(__START_AT as string)))  as member_key,
    bene_id,
    birth_year,
    sex_code,
    state_code,
    zip3,
    entitlement_reason_curr,
    esrd_indicator,
    is_deceased,
    death_year,
    __START_AT                                                 as valid_from_year,
    __END_AT                                                   as valid_to_year,
    __END_AT is null                                           as is_current
from {{ source('gold_lakeflow', 'dim_member_history') }}