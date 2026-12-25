-- Colorectal cancer screening rate by year (simplified, based on HEDIS COL; not the licensed NCQA measure).
-- Eligible: ages 45-75 in the measurement year, 12 months of Part B, no colorectal cancer (CCW) to date.
-- Screened: a qualifying screening within its look-back window (colonoscopy 10y, sigmoidoscopy 5y,
-- CT colonography 5y, stool DNA 3y, FOBT 1y). Codes live in the quality_measure_codes seed.
-- years_of_history: claims only start in 2015, so long look-backs are truncated in early years.

with codes as (
    select service_type, code, lookback_years
    from {{ ref('quality_measure_codes') }}
    where measure = 'colorectal_screening'
),

first_claim_year as (
    select min(service_year) as first_year
    from {{ ref('fact_claim') }}
),

member_years as (
    select
        dm.bene_id,
        mm.enrollment_year              as year,
        max(dm.birth_year)              as birth_year,
        sum(mm.part_b_month)            as part_b_months
    from {{ ref('fact_member_month') }} mm
    join {{ ref('dim_member') }} dm on dm.member_key = mm.member_key
    group by dm.bene_id, mm.enrollment_year
),

colorectal_cancer as (
    select dm.bene_id, min(f.year) as first_cancer_year
    from {{ ref('fact_member_condition') }} f
    join {{ ref('dim_member') }} dm on dm.member_key = f.member_key
    where f.condition_key = 'cancer_colorectal'
    group by dm.bene_id
),

eligible as (
    select my.bene_id, my.year
    from member_years my
    left join colorectal_cancer cc on cc.bene_id = my.bene_id
    where my.year - my.birth_year between 45 and 75
      and my.part_b_months = 12
      and (cc.first_cancer_year is null or cc.first_cancer_year > my.year)
),

screenings as (
    select distinct
        dm.bene_id,
        l.service_year,
        c.service_type,
        c.lookback_years
    from {{ ref('fact_claim_line') }} l
    join {{ ref('dim_member') }} dm on dm.member_key = l.member_key
    join codes c on c.code = trim(l.hcpcs_code)
),

screened as (
    select distinct e.bene_id, e.year
    from eligible e
    join screenings s
      on  s.bene_id = e.bene_id
      and s.service_year between e.year - s.lookback_years + 1 and e.year
)

select
    e.year,
    count(*)                                                        as eligible_members,
    count(s.bene_id)                                                as screened_members,
    round(100.0 * count(s.bene_id) / count(*), 2)                   as screening_rate_pct,
    e.year - max(fc.first_year) + 1                                 as years_of_history,
    coalesce(max(yc.is_complete_year), false)                       as is_complete_year
from eligible e
left join screened s
       on s.bene_id = e.bene_id and s.year = e.year
cross join first_claim_year fc
left join {{ ref('year_completeness') }} yc on yc.year = e.year
group by e.year