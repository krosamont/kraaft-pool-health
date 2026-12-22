-- 1 row per event (latest version), with normalised name and dates.
--
-- Incremental, to scale: each run only reads the raw rows of loads it has not seen yet
-- (_dlt_load_id greater than the last one processed), and merges them on event_id, so a
-- newer version of an event replaces the older one. Late events arrive in a new load, so
-- they are picked up whatever their date: no lookback window is needed.
-- On BigQuery the table is partitioned by event day and clustered by user and event name:
-- the weekly models only scan the days and users they need.
{{
    config(
        materialized='incremental',
        unique_key='event_id',
        incremental_strategy=('merge' if target.type == 'bigquery' else 'delete+insert'),
        on_schema_change='append_new_columns',
        partition_by=(
            {'field': 'occurred_at', 'data_type': 'timestamp', 'granularity': 'day'}
            if target.type == 'bigquery' else none
        ),
        cluster_by=(['user_id', 'event_name'] if target.type == 'bigquery' else none),
        tags=['staging', 'events'],
        meta={
            'grain': 'one row per event_id',
            'primary_key': ['event_id'],
            'contains_pii': false,
        },
    )
}}

with source as (

    select * from {{ source('raw', 'raw_events') }}
    {% if is_incremental() %}
        -- Only the loads this model has not processed yet.
        where _dlt_load_id > (select max(this_model.dlt_load_id) from {{ this }} as this_model)
    {% endif %}

),

ranked as (

    -- Several versions of the same event can arrive (overlapping pages, updated event):
    -- keep the most recent one.
    select
        *,
        row_number() over (
            partition by id
            order by {{ parse_utc_timestamp('updated_at') }} desc, _dlt_load_id desc
        ) as version_rank
    from source

)

select
    id as event_id,
    user_id,
    -- view-home / view_home / View-Home: 18% of home views use the variants.
    lower(replace(trim(name), '_', '-')) as event_name,
    lower(trim(platform)) as platform,
    -- Every name the API used for this field (occuredAt until 2026-08-24, then occurredAt),
    -- listed in dbt_project.yml: raw keeps them as received.
    {{ parse_utc_timestamp(
        coalesce_columns(source('raw', 'raw_events'), var('occurred_at_columns'))
    ) }} as occurred_at,
    {{ parse_utc_timestamp('updated_at') }} as updated_at,
    -- Load that brought this version: the incremental cursor of this model.
    _dlt_load_id as dlt_load_id
from ranked
where version_rank = 1
