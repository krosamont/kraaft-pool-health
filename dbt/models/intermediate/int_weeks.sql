-- Complete weeks to score (Monday -> Sunday, Europe/Paris).
-- The current week is excluded, and "current" is based on data freshness rather than the
-- clock: a broken ingestion does not produce empty, all-red weeks.
-- Model configuration (the only one: dbt_project.yml no longer sets materializations).
-- primary_key: never null, never duplicated (blocking unique / not_null tests in the
-- .yml: dbt build stops and does not build downstream models).
{{
    config(
        materialized='view',
        tags=['intermediate', 'calendar'],
        meta={
            'grain': 'one row per complete week',
            'primary_key': ['week_start'],
            'contains_pii': false,
        },
    )
}}

with spine as (

    {{ dbt_utils.date_spine(
        datepart="week",
        start_date="cast('" ~ var('first_week') ~ "' as date)",
        end_date=add_days('current_date', 7)
    ) }}

),

freshness as (

    select {{ week_start(business_date('max(updated_at)')) }} as current_week_start
    from {{ ref('stg_events') }}

)

select
    cast(spine.date_week as date) as week_start,
    {{ add_days('spine.date_week', 6) }} as week_end
from spine
cross join freshness
where cast(spine.date_week as date) < freshness.current_week_start
