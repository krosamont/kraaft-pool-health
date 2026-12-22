-- 1 row per pool. Names are not unique (two "gotham-tp"): always join on pool_id.
-- Model configuration (the only one: dbt_project.yml no longer sets materializations).
-- primary_key: never null, never duplicated (blocking unique / not_null tests in the
-- .yml: dbt build stops and does not build downstream models).
{{
    config(
        materialized='view',
        tags=['staging', 'pools'],
        meta={
            'grain': 'one row per pool_id',
            'primary_key': ['pool_id'],
            'contains_pii': false,
        },
    )
}}

{%- set excluded = var("excluded_pool_names") -%}
{%- if excluded is string %}{% set excluded = [excluded] %}{% endif %}

select
    id as pool_id,
    trim(name) as pool_name,
    cast({{ clean_null('created_at') }} as date) as created_date,
    cast({{ clean_null('archived_at') }} as date) as archived_date,
    trim(name) in ('{{ excluded | join("', '") }}') as is_internal_pool
from {{ source('raw', 'raw_pools') }}
