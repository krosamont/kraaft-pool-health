-- 1 ligne par pool. Attention : le nom n'est pas unique (deux pools 'gotham-tp').
select
    id as pool_id,
    trim(name) as pool_name,
    cast({{ clean_null('created_at') }} as date) as created_date,
    cast({{ clean_null('archived_at') }} as date) as archived_date,
    trim(name) in (
        {%- for n in var('excluded_pool_names') %}'{{ n }}'{{ ", " if not loop.last }}{% endfor -%}
    ) as is_internal
from {{ source('raw', 'raw_pools') }}
