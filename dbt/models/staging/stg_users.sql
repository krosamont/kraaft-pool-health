-- 1 ligne par user. L'export contient des ids en double : on garde la version la plus récente.
-- Volontairement, ni nom ni e-mail ne sortent d'ici : la suite n'en a pas besoin.
with source as (

    select * from {{ source('raw', 'raw_users') }}

),

ranked as (

    select
        *,
        row_number() over (
            partition by id
            order by updated_at desc, _dlt_id desc
        ) as version_rank
    from source

)

select
    id as user_id,
    coalesce(
        lower(trim(email)) like '%@{{ var("internal_email_domain") }}',
        false
    ) as is_internal,
    {{ parse_utc_timestamp('created_at') }} as created_at,
    {{ parse_utc_timestamp('updated_at') }} as updated_at,
    {{ parse_utc_timestamp('deleted_at') }} as deleted_at
from ranked
where version_rank = 1
