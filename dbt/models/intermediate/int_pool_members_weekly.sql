-- Denominator: each pool's users, as of Sunday night of each week (open membership,
-- active account, active pool), excluding Kraaft employees and the demo pool.
-- Rebuilt from join and leave dates: a corrected date also corrects the past.
-- Reads the latest version of each row from the snapshots (dbt_valid_to is null).
-- Table rather than view: it is a (memberships x weeks) cross product, the largest
-- intermediate result, read by every score model.
-- Model configuration (the only one: dbt_project.yml no longer sets materializations).
-- primary_key: never null, never duplicated (blocking unique / not_null tests in the
-- .yml: dbt build stops and does not build downstream models).
{{
    config(
        materialized='table',
        tags=['intermediate', 'health_score'],
        meta={
            'grain': 'one row per (week, pool, user)',
            'primary_key': ['week_start', 'pool_id', 'user_id'],
            'contains_pii': false,
        },
    )
}}

with weeks as (

    select * from {{ ref('int_weeks') }}

),

memberships as (

    select
        user_id,
        pool_id,
        {{ business_date('joined_at') }} as joined_date,
        {{ business_date('left_at') }} as left_date
    from {{ ref('snap_pool_memberships') }}
    where dbt_valid_to is null   -- latest version only

),

users as (

    select
        user_id,
        {{ business_date('deleted_at') }} as deleted_date
    from {{ ref('snap_users') }}
    where
        dbt_valid_to is null   -- latest version only
        and not is_kraaft_employee

),

pools as (

    select * from {{ ref('snap_pools') }}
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
