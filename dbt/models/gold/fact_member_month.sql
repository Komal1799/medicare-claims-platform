-- Member month fact (periodic snapshot): one row per member per month of the enrollment file.
-- part_a_month / part_b_month / part_d_month are 1 or 0, so SUM gives member months directly.
-- This is the PMPM denominator: spend / member months, using the Medicare part that pays.

with months as (
    select * from {{ source('silver', 'beneficiary_month') }}
),

members as (
    select member_key, bene_id, valid_from_year, valid_to_year
    from {{ ref('dim_member') }}
)

select
    md5(concat_ws('|', mo.bene_id, cast(mo.enrollment_year as string), cast(mo.month as string)))
                                                                as member_month_key,
    m.member_key,
    cast(date_format(mo.month_start_date, 'yyyyMMdd') as int)  as month_date_key,
    mo.enrollment_year,
    mo.month,
    mo.entitlement_code,
    mo.partd_contract_id,

    -- measures: 1 if covered that month, else 0
    cast(mo.has_part_a as int)                                  as part_a_month,
    cast(mo.has_part_b as int)                                  as part_b_month,
    cast(mo.has_part_d as int)                                  as part_d_month

from months mo
left join members m
       on  m.bene_id = mo.bene_id
       and mo.enrollment_year >= m.valid_from_year
       and (m.valid_to_year is null or mo.enrollment_year < m.valid_to_year)