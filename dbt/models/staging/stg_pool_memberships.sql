-- 1 row per (user, pool). The export repeats some pairs: 20 exact duplicates, and nothing
-- prevents two rows of the same pair from differing (role, dates). Rule, in this order:
-- latest joinedAt, then an open membership, then the highest role (admin, member, guest).
{{
    config(
        materialized='view',
        tags=['staging'],
        meta={
            'grain': 'one row per (user_id, pool_id)',
            'primary_key': ['membership_id'],
            'contains_pii': false,
        },
    )
}}

with source as (

    select
        `userId` as user_id,
        `poolId` as pool_id,
        -- "role" is a reserved SQL word, kept because it is the source and business name.
        lower(trim(role)) as role,  -- noqa: RF04
        safe_cast(`joinedAt` as timestamp) as joined_at,
        safe_cast(`leftAt` as timestamp) as left_at
    from {{ source('raw', 'raw_pool_memberships') }}

),

ranked as (

    select
        user_id,
        pool_id,
        role,
        joined_at,
        left_at,
        row_number() over (
            partition by user_id, pool_id
            order by
                joined_at desc,
                case when left_at is null then 0 else 1 end,
                case role when 'admin' then 0 when 'member' then 1 else 2 end
        ) as row_rank
    from source

)

select
    to_hex(md5(concat(user_id, '-', pool_id))) as membership_id,
    user_id,
    pool_id,
    role,
    joined_at,
    left_at
from ranked
where row_rank = 1
