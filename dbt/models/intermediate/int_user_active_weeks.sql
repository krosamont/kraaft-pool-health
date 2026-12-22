-- Numerator: the weeks in which a user opened the home screen at least once.
-- Events carry no pool: a user in two pools counts as active in both.
--
-- A table rebuilt on every run, from stg_events (which holds the latest version of each
-- event). An event corrected to another week or another user therefore moves its activity:
-- an incremental table could only add user-weeks, never remove the old one.
-- It stays cheap: only view-home events are read (stg_events is clustered by event name),
-- and the result is one row per user and week.
{{
    config(
        materialized='table',
        cluster_by=['week_start', 'user_id'],
        tags=['intermediate'],
        meta={
            'grain': 'one row per (user, week) with activity',
            'primary_key': ['user_id', 'week_start'],
            'contains_pii': false,
        },
    )
}}

select distinct
    user_id,
    date_trunc(date(occurred_at, '{{ var("business_timezone") }}'), isoweek) as week_start
from {{ ref('stg_events') }}
where event_name = '{{ var("health_event_name") }}'
