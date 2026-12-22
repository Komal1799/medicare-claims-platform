-- PMPM: covered spend per member month, by year and Medicare part.
-- Part A = inpatient, SNF, hospice, home health (HHA assigned to A by convention)
-- Part B = carrier, outpatient, DME
-- Part D = prescription drug fills (plan-paid amount)
-- Spend excludes quarantined records; each part is divided by its own member months.
-- Year completeness comes from the shared year_completeness model.

with medical_spend as (
    select
        f.service_year                                                   as year,
        case when ct.medicare_part in ('A', 'A or B') then 'A' else 'B' end as medicare_part,
        count(*)                                                         as claims,
        sum(f.covered_paid_amt)                                          as covered_spend,
        sum(case when f.is_excluded_from_spend then f.medicare_paid_amt else 0 end) as excluded_spend
    from {{ ref('fact_claim') }} f
    join {{ ref('dim_claim_type') }} ct on ct.claim_type = f.claim_type
    group by 1, 2
),

rx_spend as (
    select
        service_year                                                     as year,
        'D'                                                              as medicare_part,
        count(*)                                                         as claims,
        sum(covered_plan_paid_amt)                                       as covered_spend,
        sum(case when is_excluded_from_spend then plan_paid_amt else 0 end) as excluded_spend
    from {{ ref('fact_rx_event') }}
    group by 1
),

all_spend as (
    select * from medical_spend
    union all
    select * from rx_spend
),

member_months as (
    select
        enrollment_year     as year,
        sum(part_a_month)   as part_a_months,
        sum(part_b_month)   as part_b_months,
        sum(part_d_month)   as part_d_months
    from {{ ref('fact_member_month') }}
    group by 1
)

select
    concat(cast(s.year as string), '-', s.medicare_part)    as pmpm_key,
    s.year,
    s.medicare_part,
    s.claims,
    s.covered_spend,
    s.excluded_spend,
    case s.medicare_part
        when 'A' then mm.part_a_months
        when 'B' then mm.part_b_months
        else          mm.part_d_months
    end                                                     as member_months,
    round(s.covered_spend / nullif(
        case s.medicare_part
            when 'A' then mm.part_a_months
            when 'B' then mm.part_b_months
            else          mm.part_d_months
        end, 0), 2)                                         as pmpm,
    yc.months_with_full_volume,
    coalesce(yc.is_complete_year, false)                    as is_complete_year
from all_spend s
join member_months mm on mm.year = s.year
left join {{ ref('year_completeness') }} yc on yc.year = s.year