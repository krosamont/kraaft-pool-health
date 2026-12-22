-- 1 row per (user, pool). The export has 20 exact duplicate rows; if two rows of the same
-- pair differed, the uniqueness test on membership_id would fail.
-- Model configuration (the only one: dbt_project.yml no longer sets materializations).
-- primary_key: never null, never duplicated (blocking unique / not_null tests in the
-- .yml: dbt build stops and does not build downstream models).
{{
    config(
        materialized='view',
        tags=['staging', 'memberships'],
        meta={
            'grain': 'one row per (user_id, pool_id)',
            'primary_key': ['membership_id'],
            'contains_pii': false,
        },
    )
}}

with source as (

    select distinct
        user_id,
        pool_id,
        -- "role" is a reserved SQL word, kept because it is the source and business name.
        lower(trim(role)) as role,  -- noqa: RF04
        {{ parse_utc_timestamp('joined_at') }} as joined_at,
        {{ parse_utc_timestamp('left_at') }} as left_at
    from {{ source('raw', 'raw_pool_memberships') }}

)

select
    {{ dbt_utils.generate_surrogate_key(['user_id', 'pool_id']) }} as membership_id,
    *
from source
