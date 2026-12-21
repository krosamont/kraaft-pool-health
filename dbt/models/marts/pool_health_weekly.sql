-- La table que le CS ouvre le lundi : 1 ligne par pool et par semaine complète.
with members as (

    select * from {{ ref('int_pool_members_weekly') }}

),

active as (

    select * from {{ ref('int_user_active_weeks') }}

),

pools as (

    select * from {{ ref('stg_pools') }}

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
        lag(active_rate) over (partition by pool_id order by week_start) as previous_active_rate,
        lag(health_status) over (partition by pool_id order by week_start) as previous_health_status,
        max(week_start) over () as latest_week_start
    from scored

)

select
    with_history.week_start,
    with_history.week_end,
    with_history.pool_id,
    pools.pool_name,
    with_history.total_users,
    with_history.active_users,
    with_history.total_users - with_history.active_users as inactive_users,
    round(with_history.active_rate, 4) as active_rate,
    with_history.health_status,
    round(with_history.previous_active_rate, 4) as previous_active_rate,
    with_history.previous_health_status,
    round(with_history.active_rate - with_history.previous_active_rate, 4) as active_rate_change,
    case
        when with_history.previous_health_status is null then 'nouveau'
        when {{ health_rank('with_history.health_status') }}
            < {{ health_rank('with_history.previous_health_status') }} then 'en baisse'
        when {{ health_rank('with_history.health_status') }}
            > {{ health_rank('with_history.previous_health_status') }} then 'en hausse'
        else 'stable'
    end as health_trend,
    with_history.week_start = with_history.latest_week_start as is_latest_week
from with_history
inner join pools on with_history.pool_id = pools.pool_id
