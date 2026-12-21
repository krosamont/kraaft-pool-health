-- 1 ligne par (user, pool). L'export contient des lignes strictement en double.
with source as (

    select distinct
        user_id,
        pool_id,
        lower(trim(role)) as role,
        {{ parse_utc_timestamp('joined_at') }} as joined_at,
        {{ parse_utc_timestamp('left_at') }} as left_at
    from {{ source('raw', 'raw_pool_memberships') }}

)

select
    {{ dbt_utils.generate_surrogate_key(['user_id', 'pool_id']) }} as membership_id,
    *
from source
