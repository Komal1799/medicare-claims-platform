-- Member condition fact (factless): one row per member per year per CCW chronic condition MET.
-- Applies the CCW algorithm: reference period look-back, qualifying claim types, and
-- "2 claims" = 2 different claim through dates. Exclusion codes disqualify the claim.
-- Inpatient stays with a social_circumstance principal diagnosis are not used as evidence.
-- Not implemented: the BETOS rule for DME/ambulance-only carrier claims (no BETOS reference data).

with condition_rules as (
    select condition_key, reference_period_years, single_claim_types, two_claim_types
    from {{ ref('dim_condition') }}
),

claim_conditions as (
    select distinct b.claim_id, dc.condition_key
    from {{ ref('bridge_claim_diagnosis') }} b
    join {{ ref('bridge_diagnosis_condition') }} dc
      on dc.diagnosis_code = b.diagnosis_code
     and dc.code_role = 'include'
),

claim_exclusions as (
    select distinct b.claim_id, dc.condition_key
    from {{ ref('bridge_claim_diagnosis') }} b
    join {{ ref('bridge_diagnosis_condition') }} dc
      on dc.diagnosis_code = b.diagnosis_code
     and dc.code_role = 'exclude'
),

evidence as (
    select
        dm.bene_id,
        cc.condition_key,
        f.claim_type,
        f.service_date_key,
        f.service_year,
        r.reference_period_years,
        array_contains(r.single_claim_types, f.claim_type)   as is_single_type,
        array_contains(r.two_claim_types, f.claim_type)      as is_two_type
    from claim_conditions cc
    left anti join claim_exclusions ce
           on ce.claim_id = cc.claim_id
          and ce.condition_key = cc.condition_key
    join {{ ref('fact_claim') }} f   on f.claim_id = cc.claim_id
    join {{ ref('dim_member') }} dm  on dm.member_key = f.member_key
    join condition_rules r           on r.condition_key = cc.condition_key
    where not (f.claim_type = 'inpatient' and f.principal_dx_category = 'social_circumstance')
),

member_years as (
    select distinct
        dm.bene_id,
        mm.enrollment_year   as year,
        mm.member_key
    from {{ ref('fact_member_month') }} mm
    join {{ ref('dim_member') }} dm on dm.member_key = mm.member_key
),

windowed as (
    select
        my.member_key,
        my.year,
        e.condition_key,
        max(case when e.is_single_type then 1 else 0 end)                as has_single_claim,
        count(distinct case when e.is_two_type then e.service_date_key end) as two_type_claim_days
    from member_years my
    join evidence e
      on  e.bene_id = my.bene_id
      and e.service_year between my.year - e.reference_period_years + 1 and my.year
    group by my.member_key, my.year, e.condition_key
)

select
    md5(concat_ws('|', member_key, cast(year as string), condition_key))  as member_condition_key,
    member_key,
    year,
    condition_key,
    has_single_claim = 1                                                   as met_by_single_claim,
    two_type_claim_days >= 2                                               as met_by_two_claims
from windowed
where has_single_claim = 1
   or two_type_claim_days >= 2