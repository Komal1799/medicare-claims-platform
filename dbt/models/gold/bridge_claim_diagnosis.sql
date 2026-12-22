-- Bridge: claims to diagnoses (many-to-many). One row per distinct diagnosis per claim.
-- dx_issue labels invalid codes (e.g. missing_7th_character); null means the code is valid.

select
    concat_ws('|', d.claim_id, d.diagnosis_code)   as claim_diagnosis_key,
    d.claim_id,
    d.diagnosis_code,
    d.diagnosis_position,
    d.is_principal,
    q.failure_reason                               as dx_issue
from {{ source('silver', 'claim_diagnosis') }} d
left join {{ source('silver', 'claim_diagnosis_quarantine') }} q
       on  q.claim_id       = d.claim_id
       and q.diagnosis_code = d.diagnosis_code