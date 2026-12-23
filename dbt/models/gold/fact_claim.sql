-- Claim fact: one row per claim, all 7 fee-for-service claim types.
-- Joined to the member version valid in the claim's service year (point-in-time).
-- Quarantined claims are KEPT and flagged; covered_paid_amt excludes them from spend.
-- principal_dx_category separates clinical claims from social/administrative principal diagnoses
-- (external cause, social factor Z codes, maltreatment), which behave as recurring weekly encounters.

with claims as (
    select * from {{ source('silver', 'claim_header') }}
),

excluded as (
    select claim_id, failure_reason
    from {{ source('silver', 'claim_header_quarantine') }}
),

principal_dx_issues as (
    select claim_id, failure_reason
    from {{ source('silver', 'claim_diagnosis_quarantine') }}
    where is_principal
),

members as (
    select member_key, bene_id, valid_from_year, valid_to_year
    from {{ ref('dim_member') }}
)

select
    c.claim_id,
    m.member_key,
    c.claim_type,
    cast(date_format(c.claim_thru_date, 'yyyyMMdd') as int)     as service_date_key,
    cast(date_format(c.claim_from_date, 'yyyyMMdd') as int)     as from_date_key,
    cast(date_format(c.admission_date, 'yyyyMMdd') as int)      as admission_date_key,
    cast(date_format(c.discharge_date, 'yyyyMMdd') as int)      as discharge_date_key,
    c.service_year,
    c.principal_diagnosis_code,
    c.drg_code,
    c.provider_number,
    c.billing_npi,
    c.attending_npi,

    -- measures
    c.medicare_paid_amt,
    case when e.claim_id is null then c.medicare_paid_amt else 0 end  as covered_paid_amt,
    c.primary_payer_paid_amt,
    c.total_charge_amt,
    c.utilization_days,
    datediff(c.discharge_date, c.admission_date)                as length_of_stay,

    -- flags
    e.claim_id is not null                                      as is_excluded_from_spend,
    e.failure_reason                                            as exclusion_reason,
    p.failure_reason                                            as principal_dx_issue,
    case
        when c.principal_diagnosis_code rlike '^[V-Y]'                then 'social_circumstance'
        when c.principal_diagnosis_code rlike '^Z(5[5-9]|6[0-5]|73)'  then 'social_circumstance'
        when c.principal_diagnosis_code rlike '^T74'                  then 'social_circumstance'
        when p.failure_reason is not null                             then 'clinical_invalid_code'
        else 'clinical'
    end                                                         as principal_dx_category

from claims c
left join members m
       on  m.bene_id = c.bene_id
       and c.service_year >= m.valid_from_year
       and (m.valid_to_year is null or c.service_year < m.valid_to_year)
left join excluded e             on e.claim_id = c.claim_id
left join principal_dx_issues p  on p.claim_id = c.claim_id