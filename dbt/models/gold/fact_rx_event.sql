-- Part D fact: one row per prescription fill.
-- Fills outside Part D coverage are KEPT and flagged; covered_plan_paid_amt excludes them.
-- brand_generic_code is deliberately omitted: it is randomly assigned in this synthetic data.

with fills as (
    select * from {{ source('silver', 'rx_event') }}
),

excluded as (
    select pde_id, failure_reason
    from {{ source('silver', 'rx_event_quarantine') }}
),

members as (
    select member_key, bene_id, valid_from_year, valid_to_year
    from {{ ref('dim_member') }}
)

select
    f.pde_id,
    m.member_key,
    cast(date_format(f.service_date, 'yyyyMMdd') as int)   as service_date_key,
    f.service_year,
    f.ndc_code,
    f.prescriber_id,
    f.plan_contract_id,

    -- measures
    f.quantity_dispensed,
    f.days_supply,
    f.patient_paid_amt,
    f.plan_paid_amt,
    case when e.pde_id is null then f.plan_paid_amt else 0 end  as covered_plan_paid_amt,
    f.total_cost_amt,

    -- flags
    e.pde_id is not null                                    as is_excluded_from_spend,
    e.failure_reason                                        as exclusion_reason

from fills f
left join members m
       on  m.bene_id = f.bene_id
       and f.service_year >= m.valid_from_year
       and (m.valid_to_year is null or f.service_year < m.valid_to_year)
left join excluded e on e.pde_id = f.pde_id