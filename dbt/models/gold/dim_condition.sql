-- Chronic condition dimension: one row per CMS CCW chronic condition (30 rows).
-- The CCW qualifying-claims rule is translated from text into structured claim type lists:
--   single_claim_types: ONE claim of any of these types qualifies
--   two_claim_types:    TWO claims of these types, on different days, qualify
-- DME never counts (CCW: carrier = claim types 71/72 only).

with base as (
    select
        condition_key,
        condition_name,
        max(reference_period_years)                                    as reference_period_years,
        max(qualifying_claims_rule)                                    as qualifying_claims_rule,
        count(case when code_role = 'include' then 1 end)              as include_code_count,
        count(case when code_role = 'exclude' then 1 end)              as exclude_code_count,
        max(ccw_version)                                               as ccw_version
    from {{ source('silver', 'ref_ccw_condition_code') }}
    group by condition_key, condition_name
),

ruled as (
    select
        *,
        case
            when lower(qualifying_claims_rule) like 'at least 1 inpatient claim%'                    then 'inpatient_only'
            when lower(qualifying_claims_rule) like '%inpatient/snf/hha claim or 2 hop/carrier%'     then 'institutional_or_2_professional'
            when lower(qualifying_claims_rule) like '%inpatient/snf claim or 2 hop/carrier%'         then 'inpatient_snf_or_2_professional'
            when lower(qualifying_claims_rule) like 'at least 1 hop or carrier%'                     then 'professional_only'
            when lower(qualifying_claims_rule) like 'at least 1 inpatient, snf, hop or carrier%'     then 'any_one_inpatient_snf_professional'
            when lower(qualifying_claims_rule) like 'at least 1 inpatient, hop or carrier%'          then 'any_one_inpatient_professional'
        end as rule_type
    from base
)

select
    *,
    case rule_type
        when 'inpatient_only'                       then array('inpatient')
        when 'institutional_or_2_professional'      then array('inpatient', 'snf', 'hha')
        when 'inpatient_snf_or_2_professional'      then array('inpatient', 'snf')
        when 'professional_only'                    then array('outpatient', 'carrier')
        when 'any_one_inpatient_snf_professional'   then array('inpatient', 'snf', 'outpatient', 'carrier')
        when 'any_one_inpatient_professional'       then array('inpatient', 'outpatient', 'carrier')
    end as single_claim_types,
    case rule_type
        when 'institutional_or_2_professional'      then array('outpatient', 'carrier')
        when 'inpatient_snf_or_2_professional'      then array('outpatient', 'carrier')
        else cast(array() as array<string>)
    end as two_claim_types
from ruled