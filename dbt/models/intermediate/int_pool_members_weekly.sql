-- Denominator: each pool's users, as of Sunday night of each week (open membership,
-- active account, active pool), excluding Kraaft employees and the demo pool.
-- Rebuilt from join and leave dates: a corrected date also corrects the past.
-- Reads the latest version of each row from the snapshots (dbt_valid_to is null).
-- Table rather than view: it is a (memberships x weeks) cross product, the largest
-- intermediate result, read by every score model.
{{
    config(
        materialized='table',
        tags=['intermediate'],
        meta={
            'grain': 'one row per (week, pool, user)',
            'primary_key': ['week_start', 'pool_id', 'user_id'],
            'contains_pii': false,
        },
    )
}}

with weeks as (

    select
        week_start,
        week_end
    from {{ ref('int_weeks') }}

),

memberships as (

    select
        user_id,
        pool_id,
        date(joined_at, '{{ var("business_timezone") }}') as joined_date,
        date(left_at, '{{ var("business_timezone") }}') as left_date
    from {{ ref('snap_pool_memberships') }}
    where dbt_valid_to is null   -- latest version only

),

users as (

    select
        user_id,
        date(deleted_at, '{{ var("business_timezone") }}') as deleted_date
    from {{ ref('snap_users') }}
    where
        dbt_valid_to is null   -- latest version only
        and not is_kraaft_employee

),

pools as (

    select
        pool_id,
        created_date,
        archived_date
    from {{ ref('snap_pools') }}
    where
        dbt_valid_to is null   -- latest version only
        and not is_internal_pool

)

select
    weeks.week_start,
    weeks.week_end,
    memberships.pool_id,
    memberships.user_id
from memberships
-- inner join: drops memberships to a pool missing from pools.csv, and Kraaft employees.
inner join users on memberships.user_id = users.user_id
inner join pools on memberships.pool_id = pools.pool_id
cross join weeks
where
    memberships.joined_date <= weeks.week_end
    and (memberships.left_date is null or memberships.left_date > weeks.week_end)
    and (users.deleted_date is null or users.deleted_date > weeks.week_end)
    and pools.created_date <= weeks.week_end
    and (pools.archived_date is null or pools.archived_date > weeks.week_end)
