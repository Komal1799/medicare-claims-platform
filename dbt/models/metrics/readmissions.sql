-- 30-day readmission rate, by discharge year (simplified, not the official CMS HRRP measure).
-- Index stay: a covered inpatient claim with admission and discharge dates.
-- Inpatient stays with a social_circumstance principal diagnosis are excluded (not clinical admissions).
-- Readmission: another inpatient admission for the same person 1-30 days after discharge.
--   Same-day admissions are treated as transfers, not readmissions.
--   Planned/recurring proxy: a readmission with the SAME principal diagnosis as the index stay,
--   at an exact multiple of 7 days, is treated as a scheduled recurring encounter and not counted.
--   (CMS excludes planned readmissions via a procedure-based algorithm; this data lacks that detail.)
-- Only discharges with a full 30-day follow-up window in the data are counted (avoids right-censoring);
-- the window end is data-driven, so it extends automatically as new data arrives.

with stays as (
    select
        f.claim_id,
        dm.bene_id,
        f.principal_diagnosis_code,
        to_date(cast(f.admission_date_key as string), 'yyyyMMdd')   as admission_date,
        to_date(cast(f.discharge_date_key as string), 'yyyyMMdd')   as discharge_date
    from {{ ref('fact_claim') }} f
    left join {{ ref('dim_member') }} dm on dm.member_key = f.member_key
    where f.claim_type = 'inpatient'
      and not f.is_excluded_from_spend
      and f.principal_dx_category <> 'social_circumstance'
      and f.admission_date_key is not null
      and f.discharge_date_key is not null
),

data_window as (
    select max(admission_date) as last_admission_date
    from stays
),

candidate_readmits as (
    select
        s.claim_id,
        n.admission_date,
        (n.principal_diagnosis_code = s.principal_diagnosis_code
         and datediff(n.admission_date, s.discharge_date) % 7 = 0)  as is_planned_pattern
    from stays s
    join stays n
      on  n.bene_id        = s.bene_id
      and n.claim_id      <> s.claim_id
      and n.admission_date >  s.discharge_date
      and n.admission_date <= date_add(s.discharge_date, 30)
),

readmit_flags as (
    select
        claim_id,
        max(case when not is_planned_pattern then 1 else 0 end) = 1  as has_unplanned_readmit,
        max(case when is_planned_pattern then 1 else 0 end) = 1      as has_planned_readmit
    from candidate_readmits
    group by claim_id
),

flagged as (
    select
        s.claim_id,
        year(s.discharge_date)                                   as discharge_year,
        coalesce(rf.has_unplanned_readmit, false)                as is_readmitted,
        coalesce(rf.has_planned_readmit, false)
            and not coalesce(rf.has_unplanned_readmit, false)    as is_planned_only,
        s.discharge_date <= date_sub(w.last_admission_date, 30)  as has_full_window
    from stays s
    left join readmit_flags rf on rf.claim_id = s.claim_id
    cross join data_window w
)

select
    discharge_year                                                          as year,
    count(*)                                                                as total_discharges,
    sum(case when has_full_window then 1 else 0 end)                        as index_discharges,
    sum(case when has_full_window and is_readmitted then 1 else 0 end)      as readmissions,
    round(100.0 * sum(case when has_full_window and is_readmitted then 1 else 0 end)
          / nullif(sum(case when has_full_window then 1 else 0 end), 0), 2) as readmission_rate_pct,
    sum(case when has_full_window and is_planned_only then 1 else 0 end)    as planned_pattern_excluded,
    sum(case when not has_full_window then 1 else 0 end)                    as discharges_awaiting_window
from flagged
group by discharge_year