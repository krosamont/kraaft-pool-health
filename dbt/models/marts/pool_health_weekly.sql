-- CS table: 1 row per pool and complete week.
-- Fully rebuilt on every run: events arrive up to 27 days late, so past weeks still change,
-- and 432 rows are recomputed in a second.
-- Model configuration (the only one: dbt_project.yml no longer sets materializations).
-- primary_key: never null, never duplicated (blocking unique / not_null tests in the
-- .yml: dbt build stops and does not build downstream models).
{{
    config(
        materialized='table',
        tags=['marts', 'health_score', 'cs'],
        meta={
            'grain': 'one row per (pool, complete week)',
            'primary_key': ['pool_id', 'week_start'],
            'contains_pii': false,
        },
    )
}}

with members as (

    select * from {{ ref('int_pool_members_weekly') }}

),

active as (

    select * from {{ ref('int_user_active_weeks') }}

),

pools as (

    select * from {{ ref('snap_pools') }}
    where dbt_valid_to is null   -- latest version only

),

weekly as (

    select
        members.week_start,
        members.week_end,
        members.pool_id,
        count(*) as total_users,
        count(active.user_id) as active_users
    from members
    left join active
        on members.user_id = active.user_id
        and members.week_start = active.week_start
    group by 1, 2, 3

),

scored as (

    select
        *,
        active_users / total_users as active_rate,
        {{ health_status('active_users / total_users') }} as health_status
    from weekly

),

with_history as (

    select
        *,
        lag(active_rate) over (
            partition by pool_id order by week_start
        ) as previous_active_rate,
        lag(health_status) over (
            partition by pool_id order by week_start
        ) as previous_health_status,
        max(week_start) over () as latest_week_start
    from scored

),

ranked as (

    select
        *,
        {{ health_rank('health_status') }} as health_rank,
        {{ health_rank('previous_health_status') }} as previous_health_rank
    from with_history

)

select
    ranked.week_start,
    ranked.week_end,
    ranked.pool_id,
    pools.pool_name,
    ranked.total_users,
    ranked.active_users,
    ranked.total_users - ranked.active_users as inactive_users,
    -- Rounded for display; the colour is computed on the exact value.
    round(ranked.active_rate, 4) as active_rate,
    ranked.health_status,
    round(ranked.previous_active_rate, 4) as previous_active_rate,
    ranked.previous_health_status,
    round(ranked.active_rate - ranked.previous_active_rate, 4) as active_rate_change,
    case
        when ranked.previous_health_rank is null then 'new'
        when ranked.health_rank < ranked.previous_health_rank then 'declining'
        when ranked.health_rank > ranked.previous_health_rank then 'improving'
        else 'stable'
    end as health_trend,
    ranked.week_start = ranked.latest_week_start as is_latest_week
from ranked
inner join pools on ranked.pool_id = pools.pool_id
