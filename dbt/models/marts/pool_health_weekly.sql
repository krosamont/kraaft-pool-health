-- CS table: 1 row per pool and complete week.
-- Fully rebuilt on every run: events arrive up to 27 days late, so past weeks still change,
-- and 432 rows are recomputed in a second.
{{
    config(
        materialized='table',
        tags=['health_score'],
        meta={
            'grain': 'one row per (pool, complete week)',
            'primary_key': ['pool_id', 'week_start'],
            'contains_pii': false,
        },
    )
}}

with members as (

    select
        week_start,
        week_end,
        pool_id,
        user_id
    from {{ ref('int_pool_members_weekly') }}

),

active as (

    select
        user_id,
        week_start
    from {{ ref('int_user_active_weeks') }}

),

pools as (

    select
        pool_id,
        pool_name
    from {{ ref('snap_pools') }}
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
        week_start,
        week_end,
        pool_id,
        total_users,
        active_users,
        active_users / total_users as active_rate,
        -- The brief's rule. Thresholds inclusive (exactly 80% = green), in dbt_project.yml.
        case
            when active_users / total_users >= {{ var('green_threshold') }} then 'green'
            when active_users / total_users >= {{ var('orange_threshold') }} then 'orange'
            else 'red'
        end as health_status
    from weekly

),

with_history as (

    select
        week_start,
        week_end,
        pool_id,
        total_users,
        active_users,
        active_rate,
        health_status,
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
        week_start,
        week_end,
        pool_id,
        total_users,
        active_users,
        active_rate,
        health_status,
        previous_active_rate,
        previous_health_status,
        latest_week_start,
        case health_status when 'green' then 3 when 'orange' then 2 else 1 end as health_rank,
        case previous_health_status
            when 'green' then 3 when 'orange' then 2 when 'red' then 1
        end as previous_health_rank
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
