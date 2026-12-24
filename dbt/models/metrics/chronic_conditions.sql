-- Chronic condition prevalence and cost, by year and CCW condition.
-- prevalence_pct = members meeting the CCW rule / members enrolled that year.
-- Spend = covered medical + covered Part D spend per member per year (quarantined excluded).
-- Cost compares members WITH the condition vs WITHOUT. It is NOT the cost of the condition itself:
-- members' spend covers all their care, including other conditions.

with member_years as (
    select distinct dm.bene_id, mm.enrollment_year as year
    from {{ ref('fact_member_month') }} mm
    join {{ ref('dim_member') }} dm on dm.member_key = mm.member_key
),

medical as (
    select f.service_year as year, dm.bene_id, sum(f.covered_paid_amt) as medical_spend
    from {{ ref('fact_claim') }} f
    join {{ ref('dim_member') }} dm on dm.member_key = f.member_key
    group by 1, 2
),

rx as (
    select r.service_year as year, dm.bene_id, sum(r.covered_plan_paid_amt) as rx_spend
    from {{ ref('fact_rx_event') }} r
    join {{ ref('dim_member') }} dm on dm.member_key = r.member_key
    group by 1, 2
),

member_spend as (
    select
        my.year,
        my.bene_id,
        coalesce(md.medical_spend, 0) + coalesce(rx.rx_spend, 0)   as total_spend
    from member_years my
    left join medical md on md.year = my.year and md.bene_id = my.bene_id
    left join rx         on rx.year = my.year and rx.bene_id = my.bene_id
),

year_totals as (
    select year, count(*) as enrolled_members, sum(total_spend) as total_spend_all
    from member_spend
    group by year
),

member_conditions as (
    select distinct f.year, dm.bene_id, f.condition_key
    from {{ ref('fact_member_condition') }} f
    join {{ ref('dim_member') }} dm on dm.member_key = f.member_key
),

with_condition as (
    select
        mc.year,
        mc.condition_key,
        count(*)               as members_with_condition,
        sum(ms.total_spend)    as spend_with_condition
    from member_conditions mc
    join member_spend ms on ms.year = mc.year and ms.bene_id = mc.bene_id
    group by mc.year, mc.condition_key
)

select
    concat(cast(w.year as string), '-', w.condition_key)                          as chronic_condition_key,
    w.year,
    w.condition_key,
    c.condition_name,
    w.members_with_condition,
    t.enrolled_members,
    round(100.0 * w.members_with_condition / t.enrolled_members, 2)               as prevalence_pct,
    round(w.spend_with_condition / w.members_with_condition, 2)                   as avg_spend_with_condition,
    round((t.total_spend_all - w.spend_with_condition)
          / nullif(t.enrolled_members - w.members_with_condition, 0), 2)          as avg_spend_without_condition,
    coalesce(yc.is_complete_year, false)                                          as is_complete_year
from with_condition w
join year_totals t                      on t.year = w.year
join {{ ref('dim_condition') }} c       on c.condition_key = w.condition_key
left join {{ ref('year_completeness') }} yc on yc.year = w.year