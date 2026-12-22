-- Volume test: active users in the latest complete week must not fall below 50% of the
-- average of the 4 previous weeks. Such a drop more often means an incomplete load (API,
-- export) than every customer churning at once.
-- Warning only: real dips exist (August holidays), they then need checking.
{{ config(severity='warn') }}

with weekly as (

    select
        week_start,
        count(*) as active_users
    from {{ ref('int_user_active_weeks') }}
    where week_start in (select weeks.week_start from {{ ref('int_weeks') }} as weeks)
    group by 1

),

compared as (

    select
        week_start,
        active_users,
        avg(active_users) over (
            order by week_start rows between 4 preceding and 1 preceding
        ) as previous_4_weeks_avg,
        count(*) over (
            order by week_start rows between 4 preceding and 1 preceding
        ) as previous_weeks
    from weekly

)

select
    week_start,
    active_users,
    previous_4_weeks_avg
from compared
where
    week_start = (select max(all_weeks.week_start) from weekly as all_weeks)
    and previous_weeks = 4
    and active_users < 0.5 * previous_4_weeks_avg
