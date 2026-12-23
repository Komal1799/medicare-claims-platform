-- Utilization per 1,000 members per year, by year and claim type.
-- events = covered claims (quarantined claims excluded, matching PMPM).
-- Denominator = member months of the Medicare part that pays for the service.
-- avg_length_of_stay applies to inpatient and SNF stays only.
-- Inpatient stays with a social_circumstance principal diagnosis are excluded from inpatient counts.

with claims as (
    select
        f.service_year                                                      as year,
        f.claim_type,
        case when ct.medicare_part in ('A', 'A or B') then 'A' else 'B' end as medicare_part,
        f.length_of_stay,
        dm.bene_id
    from {{ ref('fact_claim') }} f
    join {{ ref('dim_claim_type') }} ct on ct.claim_type = f.claim_type
    left join {{ ref('dim_member') }} dm on dm.member_key = f.member_key
    where not f.is_excluded_from_spend
      and not (f.claim_type = 'inpatient' and f.principal_dx_category = 'social_circumstance')
),

by_type as (
    select
        year,
        claim_type,
        medicare_part,
        count(*)                    as events,
        count(distinct bene_id)     as members_using,
        avg(length_of_stay)         as avg_length_of_stay
    from claims
    group by 1, 2, 3
),

member_months as (
    select
        enrollment_year     as year,
        sum(part_a_month)   as part_a_months,
        sum(part_b_month)   as part_b_months
    from {{ ref('fact_member_month') }}
    group by 1
)

select
    concat(cast(b.year as string), '-', b.claim_type)       as utilization_key,
    b.year,
    b.claim_type,
    b.medicare_part,
    b.events,
    b.members_using,
    case b.medicare_part when 'A' then mm.part_a_months else mm.part_b_months end as member_months,
    round(b.events * 12000.0 / nullif(
        case b.medicare_part when 'A' then mm.part_a_months else mm.part_b_months end, 0), 1)
                                                            as events_per_1000,
    case when b.claim_type in ('inpatient', 'snf')
         then round(b.avg_length_of_stay, 1) end            as avg_length_of_stay,
    coalesce(yc.is_complete_year, false)                    as is_complete_year
from by_type b
join member_months mm on mm.year = b.year
left join {{ ref('year_completeness') }} yc on yc.year = b.year