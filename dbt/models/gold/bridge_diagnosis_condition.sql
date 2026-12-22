-- Bridge: diagnosis codes to CCW chronic conditions (many-to-many).
-- match_type = 'exact' for normal codes; 'prefix_6' for truncated injury codes
-- (missing 7th character), matched on the first 6 characters of the CCW code.
-- prefix_6 is a documented assumption so these conditions are not silently undercounted.

with ccw as (
    select icd10cm_code, condition_key, code_role
    from {{ source('silver', 'ref_ccw_condition_code') }}
),

dx as (
    select diagnosis_code, code_status
    from {{ ref('dim_diagnosis') }}
),

exact_matches as (
    select dx.diagnosis_code, ccw.condition_key, ccw.code_role, 'exact' as match_type
    from dx
    join ccw on ccw.icd10cm_code = dx.diagnosis_code
),

prefix_matches as (
    select dx.diagnosis_code, ccw.condition_key, ccw.code_role, 'prefix_6' as match_type
    from dx
    join ccw on left(ccw.icd10cm_code, 6) = dx.diagnosis_code
    where dx.code_status = 'missing_7th_character'
),

all_matches as (
    select * from exact_matches
    union
    select * from prefix_matches
)

select
    concat_ws('|', diagnosis_code, condition_key, code_role)  as diagnosis_condition_key,
    diagnosis_code,
    condition_key,
    code_role,
    match_type
from all_matches