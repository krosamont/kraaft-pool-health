-- 1 row per pool. Names are not unique (two "gotham-tp"): always join on pool_id.
{{
    config(
        materialized='view',
        tags=['staging'],
        meta={
            'grain': 'one row per pool_id',
            'primary_key': ['pool_id'],
            'contains_pii': false,
        },
    )
}}

select
    id as pool_id,
    trim(name) as pool_name,
    -- "null", "NULL" and empty give null.
    safe_cast(`createdAt` as date) as created_date,
    safe_cast(`archivedAt` as date) as archived_date,
    trim(name) in unnest({{ var('excluded_pool_names') }}) as is_internal_pool
from {{ source('raw', 'raw_pools') }}
