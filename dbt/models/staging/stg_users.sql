-- 1 row per user (the export has 40 duplicate ids: the most recent one is kept).
-- No name or email in the output: only the Kraaft employee flag is needed.
{{
    config(
        materialized='view',
        tags=['staging'],
        meta={
            'grain': 'one row per user_id',
            'primary_key': ['user_id'],
            'contains_pii': false,
        },
    )
}}

with ranked as (

    select
        id,
        email,
        `createdAt`,
        `updatedAt`,
        `deletedAt`,
        row_number() over (
            partition by id
            order by safe_cast(`updatedAt` as timestamp) desc, _dlt_id desc
        ) as version_rank
    from {{ source('raw', 'raw_users') }}

)

select
    id as user_id,
    coalesce(
        lower(trim(email)) like '%@{{ var("internal_email_domain") }}',
        false
    ) as is_kraaft_employee,
    -- "null", "NULL" and empty give null.
    safe_cast(`createdAt` as timestamp) as created_at,
    safe_cast(`updatedAt` as timestamp) as updated_at,
    safe_cast(`deletedAt` as timestamp) as deleted_at
from ranked
where version_rank = 1
