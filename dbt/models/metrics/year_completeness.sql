-- Year completeness: one row per service year.
-- A month is complete when its claim volume is at least half of that year's median month.
-- A year is complete only if all 12 months are complete.
-- Shared by every metric, so "complete year" has exactly one definition.

with monthly_claims as (
    select
        service_year                       as year,
        floor(service_date_key / 100)      as year_month,
        count(*)                           as claims
    from {{ ref('fact_claim') }}
    group by 1, 2
),

yearly_median as (
    select
        year,
        percentile_approx(claims, 0.5)     as median_monthly_claims
    from monthly_claims
    group by 1
)

select
    mc.year,
    ym.median_monthly_claims,
    count(*)                                                                      as months_with_claims,
    sum(case when mc.claims >= 0.5 * ym.median_monthly_claims then 1 else 0 end) as months_with_full_volume,
    sum(case when mc.claims >= 0.5 * ym.median_monthly_claims then 1 else 0 end) = 12 as is_complete_year
from monthly_claims mc
join yearly_median ym on ym.year = mc.year
group by mc.year, ym.median_monthly_claims