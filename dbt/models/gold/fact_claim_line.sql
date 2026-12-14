-- Claim line fact: one row per service line, all claim types.
-- Lines describe WHAT was done; total spend always comes from fact_claim.
-- is_hba1c_test supports the diabetes HbA1c quality measure.

with lines as (
    select * from {{ source('silver', 'claim_line') }}
),

excluded as (
    select claim_id from {{ source('silver', 'claim_header_quarantine') }}
),

members as (
    select member_key, bene_id, valid_from_year, valid_to_year
    from {{ ref('dim_member') }}
)

select
    concat_ws('-', l.claim_id, cast(l.line_number as string))   as claim_line_key,
    l.claim_id,
    l.line_number,
    m.member_key,
    l.claim_type,
    cast(date_format(l.line_service_date, 'yyyyMMdd') as int)  as line_service_date_key,
    l.service_year,
    l.hcpcs_code,
    l.revenue_center_code,
    l.performing_npi,
    l.place_of_service_code,

    -- measures
    l.units,
    l.line_charge_amt,
    l.line_allowed_amt,
    l.line_paid_amt,

    -- flags
    l.is_total_line,
    l.hcpcs_code in ('83036', '83037')                          as is_hba1c_test,
    e.claim_id is not null                                      as is_excluded_from_spend

from lines l
left join members m
       on  m.bene_id = l.bene_id
       and l.service_year >= m.valid_from_year
       and (m.valid_to_year is null or l.service_year < m.valid_to_year)
left join excluded e on e.claim_id = l.claim_id