-- Claim type dimension: one row per claim type (7 fee-for-service + Part D).
-- Source: the claim_types seed, which we maintain in the repo.

select
    claim_type,
    claim_type_name,
    billing_type,
    medicare_part,
    claim_form,
    cast(nch_claim_type_code as int) as nch_claim_type_code
from {{ ref('claim_types') }}