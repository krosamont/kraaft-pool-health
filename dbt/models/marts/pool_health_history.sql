-- Every published score and its later corrections: 1 row per version of a pool's score for
-- a week, from the snap_pool_health_weekly snapshot.
--   - Latest score: is_current_version = true (the version not replaced yet). A test checks
--     there is exactly one per (pool, week).
--   - Score CS saw on a given date D: published_at <= D and (replaced_at is null or > D).
--   - How much late events corrected a week: active_rate_change_since_first.
{{
    config(
        materialized='table',
        tags=['marts', 'health_score', 'history'],
        meta={
            'grain': 'one row per version of (pool, week)',
            'primary_key': ['pool_id', 'week_start', 'version_number'],
            'contains_pii': false,
        },
    )
}}

with versions as (

    select
        week_start,
        week_end,
        pool_id,
        pool_name,
        total_users,
        active_users,
        active_rate,
        health_status,
        dbt_valid_from as published_at,
        dbt_valid_to as replaced_at,
        row_number() over (
            partition by pool_id, week_start order by dbt_valid_from
        ) as version_number,
        first_value(active_rate) over (
            partition by pool_id, week_start order by dbt_valid_from
            rows between unbounded preceding and unbounded following
        ) as first_published_rate
    from {{ ref('snap_pool_health_weekly') }}

)

select
    week_start,
    week_end,
    pool_id,
    pool_name,
    total_users,
    active_users,
    active_rate,
    health_status,
    published_at,
    replaced_at,
    version_number,
    replaced_at is null as is_current_version,
    round(active_rate - first_published_rate, 4) as active_rate_change_since_first
from versions
