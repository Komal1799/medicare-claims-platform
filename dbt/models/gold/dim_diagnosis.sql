-- Diagnosis dimension: one row per ICD-10-CM code.
-- Includes every official FY2023 code PLUS the invalid codes found in claims,
-- so every claim diagnosis has a matching row (no orphan keys).
-- code_status says whether each code can be trusted.

with ref as (
    select
        icd10cm_code         as diagnosis_code,
        long_description     as description,
        category_code,
        category_description,
        is_billable
    from {{ source('silver', 'ref_icd10cm') }}
    where code_set_version = 'fy2023'
),

claim_code_issues as (
    select distinct diagnosis_code, failure_reason
    from {{ source('silver', 'claim_diagnosis_quarantine') }}
),

invalid_codes_not_in_ref as (
    select
        i.diagnosis_code,
        cast(null as string)        as description,
        left(i.diagnosis_code, 3)   as category_code,
        cat.long_description        as category_description,
        false                       as is_billable
    from claim_code_issues i
    left join ref r   on r.diagnosis_code   = i.diagnosis_code
    left join {{ source('silver', 'ref_icd10cm') }} cat
           on cat.icd10cm_code = left(i.diagnosis_code, 3)
          and cat.code_set_version = 'fy2023'
    where r.diagnosis_code is null
),

all_codes as (
    select * from ref
    union all
    select * from invalid_codes_not_in_ref
)

select
    a.diagnosis_code,
    coalesce(a.description, 'Invalid or truncated code: ' || a.diagnosis_code) as description,
    a.category_code,
    a.category_description,
    a.is_billable,
    coalesce(
        i.failure_reason,
        case when a.is_billable then 'valid' else 'header_code' end
    ) as code_status
from all_codes a
left join claim_code_issues i on i.diagnosis_code = a.diagnosis_code