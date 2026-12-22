-- 1 row per user (the export has 40 duplicate ids: the most recent one is kept).
-- No name or email in the output: only the Kraaft employee flag is needed.
-- Model configuration (the only one: dbt_project.yml no longer sets materializations).
-- primary_key: never null, never duplicated (blocking unique / not_null tests in the
-- .yml: dbt build stops and does not build downstream models).
{{
    config(
        materialized='view',
        tags=['staging', 'users'],
        meta={
            'grain': 'one row per user_id',
            'primary_key': ['user_id'],
            'contains_pii': false,
        },
    )
}}

with source as (

    select * from {{ source('raw', 'raw_users') }}

),

ranked as (

    select
        *,
        row_number() over (
            partition by id
            order by {{ parse_utc_timestamp('updated_at') }} desc, _dlt_id desc
        ) as version_rank
    from source

)

select
    id as user_id,
    coalesce(
        lower(trim(email)) like '%@{{ var("internal_email_domain") }}',
        false
    ) as is_kraaft_employee,
    {{ parse_utc_timestamp('created_at') }} as created_at,
    {{ parse_utc_timestamp('updated_at') }} as updated_at,
    {{ parse_utc_timestamp('deleted_at') }} as deleted_at
from ranked
where version_rank = 1
