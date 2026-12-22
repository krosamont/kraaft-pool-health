-- 1 row per event (latest version), with normalised name and dates.
--
-- Incremental: each run reads only the raw rows of loads it has not processed yet, and merges
-- them on event_id. The latest version is the one with the latest updatedAt, wherever it came
-- from: the version already in the table competes with the new ones, so an older version
-- arriving in a newer load never overwrites a newer one.
-- The table is partitioned by event day and clustered by user and event name: weekly queries
-- read only the days they need. The merge itself still reads the whole table.
{{
    config(
        materialized='incremental',
        unique_key='event_id',
        incremental_strategy='merge',
        on_schema_change='append_new_columns',
        partition_by={'field': 'occurred_at', 'data_type': 'timestamp', 'granularity': 'day'},
        cluster_by=['user_id', 'event_name'],
        tags=['staging'],
        meta={
            'grain': 'one row per event_id',
            'primary_key': ['event_id'],
            'contains_pii': false,
        },
    )
}}

with source as (

    select
        id,
        `userId`,
        name,
        platform,
        -- The API renamed occuredAt to occurredAt on 2026-08-24: raw keeps both columns.
        coalesce(`occurredAt`, `occuredAt`) as occurred_at_text,
        `updatedAt`,
        _dlt_load_id
    from {{ source('raw', 'raw_events') }}
    {% if is_incremental() %}
        where _dlt_load_id > (select max(this_model.dlt_load_id) from {{ this }} as this_model)
    {% endif %}

),

new_versions as (

    select
        id as event_id,
        `userId` as user_id,
        -- view-home / view_home / View-Home: 18% of home views use the variants.
        lower(replace(trim(name), '_', '-')) as event_name,
        lower(trim(platform)) as platform,
        -- Three formats ('...Z', '...+02:00', no offset): no offset is read as UTC.
        safe_cast(occurred_at_text as timestamp) as occurred_at,
        safe_cast(`updatedAt` as timestamp) as updated_at,
        _dlt_load_id as dlt_load_id
    from source

),

candidates as (

    select
        event_id,
        user_id,
        event_name,
        platform,
        occurred_at,
        updated_at,
        dlt_load_id
    from new_versions
    {% if is_incremental() %}
        union all
        -- The version already kept for these events.
        select
            this_model.event_id,
            this_model.user_id,
            this_model.event_name,
            this_model.platform,
            this_model.occurred_at,
            this_model.updated_at,
            this_model.dlt_load_id
        from {{ this }} as this_model
        where this_model.event_id in (select new_versions.event_id from new_versions)
    {% endif %}

),

ranked as (

    -- Overlapping pages and updated events give several versions: latest updatedAt wins.
    select
        event_id,
        user_id,
        event_name,
        platform,
        occurred_at,
        updated_at,
        -- The latest load seen for the event, even when an older version wins: the cursor
        -- of this model moves forward.
        max(dlt_load_id) over (partition by event_id) as dlt_load_id,
        row_number() over (
            partition by event_id
            order by updated_at desc, dlt_load_id desc
        ) as version_rank
    from candidates

)

select
    event_id,
    user_id,
    event_name,
    platform,
    occurred_at,
    updated_at,
    dlt_load_id
from ranked
where version_rank = 1
