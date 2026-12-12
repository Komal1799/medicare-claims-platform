-- Chronic condition dimension: one row per CMS CCW chronic condition (30 rows).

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