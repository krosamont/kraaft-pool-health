-- Numerator: the weeks in which a user opened the home screen at least once.
-- Events carry no pool: a user in two pools counts as active in both.
--
-- Incremental, to scale: a user-week can only be added, never removed, by new events. Each
-- run takes the events of loads not processed yet (dlt_load_id), computes their user-weeks,
-- and merges them on (user_id, week_start). A late event of an old week is caught too,
-- because it comes in a new load.
{{
    config(
        materialized='incremental',
        unique_key=['user_id', 'week_start'],
        incremental_strategy=('merge' if target.type == 'bigquery' else 'delete+insert'),
        cluster_by=(['week_start', 'user_id'] if target.type == 'bigquery' else none),
        tags=['intermediate', 'health_score'],
        meta={
            'grain': 'one row per (user, week) with activity',
            'primary_key': ['user_id', 'week_start'],
            'contains_pii': false,
        },
    )
}}

select
    user_id,
    {{ week_start(business_date('occurred_at')) }} as week_start,
    max(dlt_load_id) as last_dlt_load_id
from {{ ref('stg_events') }}
where
    event_name = '{{ var("health_event_name") }}'
    {% if is_incremental() %}
        and dlt_load_id > (select max(this_model.last_dlt_load_id) from {{ this }} as this_model)
    {% endif %}
group by 1, 2
