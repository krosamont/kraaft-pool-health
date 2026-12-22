-- CS working table, on top of the brief: 1 row per pool and complete week, with
--   1. trends: the rate vs the previous week, and vs the average of the 4, 8 and 12
--      previous weeks;
--   2. August holiday weeks flagged, not interpreted, and skipped by every comparison
--      (otherwise the whole back-to-work period would show as "improving");
--   3. a priority (P1, P2, P3) and its reason in plain words;
--   4. the pool's contact: an admin, with name and email.
-- A separate table so that pool_health_weekly stays exactly the brief, and so that access to
-- personal data (the contact) can be restricted to this table only.
-- The score is not recomputed: it comes from pool_health_weekly (one colour rule).
{{
    config(
        materialized='table',
        tags=['marts', 'health_score', 'cs', 'pii'],
        meta={
            'grain': 'one row per (pool, complete week)',
            'primary_key': ['pool_id', 'week_start'],
            'contains_pii': true,
        },
    )
}}

with weekly as (

    select
        week_start,
        week_end,
        pool_id,
        pool_name,
        total_users as pool_size,
        active_users,
        active_rate as usage_rate,
        health_status,
        is_latest_week,
        week_start between cast('{{ var("holiday_start") }}' as date)
        and cast('{{ var("holiday_end") }}' as date) as is_holiday_period
    from {{ ref('pool_health_weekly') }}

),

normal_weeks as (

    -- Normal weeks only, so the windows below skip the holidays.
    -- "rows between 4 preceding and 1 preceding" = the 4 rows before the current one.
    select
        pool_id,
        week_start,
        lag(usage_rate) over (partition by pool_id order by week_start) as previous_usage_rate,
        lag(health_status) over (
            partition by pool_id order by week_start
        ) as previous_health_status,
        avg(usage_rate) over (
            partition by pool_id order by week_start rows between 4 preceding and 1 preceding
        ) as average_rate_4w,
        count(*) over (
            partition by pool_id order by week_start rows between 4 preceding and 1 preceding
        ) as weeks_in_4w,
        avg(usage_rate) over (
            partition by pool_id order by week_start rows between 8 preceding and 1 preceding
        ) as average_rate_8w,
        count(*) over (
            partition by pool_id order by week_start rows between 8 preceding and 1 preceding
        ) as weeks_in_8w,
        avg(usage_rate) over (
            partition by pool_id order by week_start rows between 12 preceding and 1 preceding
        ) as average_rate_12w,
        count(*) over (
            partition by pool_id order by week_start rows between 12 preceding and 1 preceding
        ) as weeks_in_12w
    from weekly
    where not is_holiday_period

),

changes as (

    select
        weekly.*,
        normal_weeks.previous_health_status,
        normal_weeks.previous_usage_rate,
        weekly.usage_rate - normal_weeks.previous_usage_rate as usage_rate_change_1w,
        -- An average is kept only if it covers the announced number of weeks: an
        -- "8-week average" computed on 3 weeks would mislead.
        weekly.usage_rate - case
            when normal_weeks.weeks_in_4w = 4 then normal_weeks.average_rate_4w
        end as usage_rate_change_4w,
        weekly.usage_rate - case
            when normal_weeks.weeks_in_8w = 8 then normal_weeks.average_rate_8w
        end as usage_rate_change_8w,
        weekly.usage_rate - case
            when normal_weeks.weeks_in_12w = 12 then normal_weeks.average_rate_12w
        end as usage_rate_change_12w
    from weekly
    -- Holiday weeks have no comparison: they stay empty.
    left join normal_weeks
        on weekly.pool_id = normal_weeks.pool_id
        and weekly.week_start = normal_weeks.week_start

),

latest_admins as (

    -- Admins of each pool at the end of the latest complete week (same Sunday-night view as
    -- the score), from the latest version of each membership.
    select
        members.pool_id,
        members.user_id,
        memberships.joined_at
    from {{ ref('int_pool_members_weekly') }} as members
    inner join {{ ref('snap_pool_memberships') }} as memberships
        on members.pool_id = memberships.pool_id
        and members.user_id = memberships.user_id
    where
        memberships.dbt_valid_to is null
        and memberships.role = 'admin'
        and members.week_start = (select max(weeks.week_start) from {{ ref('int_weeks') }} as weeks)

),

last_activity as (

    select
        user_id,
        max(week_start) as last_active_week
    from {{ ref('int_user_active_weeks') }}
    group by 1

),

ranked_admins as (

    -- Several admins: the one who used the app most recently (most likely to answer), then
    -- the longest-standing. user_id breaks ties, so the same contact comes out every run.
    select
        latest_admins.pool_id,
        latest_admins.user_id,
        last_activity.last_active_week,
        count(*) over (partition by latest_admins.pool_id) as admin_count,
        row_number() over (
            partition by latest_admins.pool_id
            order by
                last_activity.last_active_week desc nulls last,
                latest_admins.joined_at asc,
                latest_admins.user_id asc
        ) as contact_rank
    from latest_admins
    left join last_activity on latest_admins.user_id = last_activity.user_id

),

main_contact as (

    select
        ranked_admins.pool_id,
        ranked_admins.user_id as contact_user_id,
        contacts.contact_name,
        contacts.contact_email,
        coalesce(
            ranked_admins.last_active_week
            >= (select max(weeks.week_start) from {{ ref('int_weeks') }} as weeks),
            false
        ) as contact_was_active_last_week,
        ranked_admins.admin_count
    from ranked_admins
    left join {{ ref('stg_user_contacts') }} as contacts
        on ranked_admins.user_id = contacts.user_id
    where ranked_admins.contact_rank = 1

)

select
    changes.week_start,
    changes.week_end,
    changes.pool_id,
    changes.pool_name,
    changes.pool_size,
    changes.active_users,
    changes.usage_rate,
    changes.health_status,
    -- Status of the previous normal week (holidays skipped).
    changes.previous_health_status,
    round(changes.previous_usage_rate, 4) as previous_usage_rate,
    changes.is_holiday_period,
    round(changes.usage_rate_change_1w, 4) as usage_rate_change_1w,
    {{ trend_label('changes.usage_rate_change_1w', 'changes.is_holiday_period') }} as trend_1w,
    round(changes.usage_rate_change_4w, 4) as usage_rate_change_4w,
    {{ trend_label('changes.usage_rate_change_4w', 'changes.is_holiday_period') }} as trend_4w,
    round(changes.usage_rate_change_8w, 4) as usage_rate_change_8w,
    {{ trend_label('changes.usage_rate_change_8w', 'changes.is_holiday_period') }} as trend_8w,
    -- 12 weeks needs 12 normal weeks of history: empty for now (12 weeks, 3 of holidays).
    round(changes.usage_rate_change_12w, 4) as usage_rate_change_12w,
    {{ trend_label('changes.usage_rate_change_12w', 'changes.is_holiday_period') }} as trend_12w,

    -- Who CS calls first. Thresholds in dbt_project.yml; the first true condition wins.
    case
        when changes.is_holiday_period then null
        when
            changes.health_status = 'red'
            and changes.previous_health_status in ('green', 'orange')
            then 'P1'
        when changes.usage_rate_change_4w <= {{ var('priority_p1_drop_4w') }} then 'P1'
        when changes.usage_rate_change_8w <= {{ var('priority_p1_drop_8w') }} then 'P1'
        when
            changes.health_status = 'orange'
            and changes.previous_health_status = 'green'
            then 'P2'
        when changes.usage_rate_change_4w <= {{ var('priority_p2_drop') }} then 'P2'
        when changes.usage_rate_change_8w <= {{ var('priority_p2_drop') }} then 'P2'
        when changes.health_status = 'red' then 'P2'
        else 'P3'
    end as priority,
    case
        when changes.is_holiday_period then 'holiday week, not interpreted'
        when
            changes.health_status = 'red'
            and changes.previous_health_status in ('green', 'orange')
            then 'just turned red'
        when changes.usage_rate_change_4w <= {{ var('priority_p1_drop_4w') }}
            then 'sharp drop over 4 weeks'
        when changes.usage_rate_change_8w <= {{ var('priority_p1_drop_8w') }}
            then 'steady drop over 8 weeks'
        when
            changes.health_status = 'orange'
            and changes.previous_health_status = 'green'
            then 'just turned orange'
        when changes.usage_rate_change_4w <= {{ var('priority_p2_drop') }}
            then 'drop over 4 weeks'
        when changes.usage_rate_change_8w <= {{ var('priority_p2_drop') }}
            then 'slow drop over 8 weeks'
        when changes.health_status = 'red' then 'red for several weeks'
        else 'nothing to report'
    end as priority_reason,

    -- Today's contact (latest week), repeated on every week: CS does not call the admin of
    -- three months ago.
    main_contact.contact_user_id,
    main_contact.contact_name,
    main_contact.contact_email,
    main_contact.contact_was_active_last_week,
    main_contact.admin_count,

    changes.is_latest_week

from changes
left join main_contact on changes.pool_id = main_contact.pool_id
