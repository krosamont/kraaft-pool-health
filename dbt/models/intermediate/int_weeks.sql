-- Complete weeks to score (Monday -> Sunday, Europe/Paris).
-- The current week is excluded, and "current" is based on data freshness rather than the
-- clock: a broken ingestion does not produce empty, all-red weeks.
{{
    config(
        materialized='view',
        tags=['intermediate'],
        meta={
            'grain': 'one row per complete week',
            'primary_key': ['week_start'],
            'contains_pii': false,
        },
    )
}}

with freshness as (

    select
        date_trunc(
            date(max(updated_at), '{{ var("business_timezone") }}'), isoweek
        ) as current_week_start
    from {{ ref('stg_events') }}

)

select
    week_start,
    date_add(week_start, interval 6 day) as week_end
from freshness
cross join unnest(generate_date_array(
    date '{{ var("first_week") }}',
    date_sub(freshness.current_week_start, interval 1 week),
    interval 1 week
)) as week_start
