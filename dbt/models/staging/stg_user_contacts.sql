-- Name and email of each user (latest version), for the CS contact only.
-- Kept apart from stg_users on purpose: the health score needs no personal data, so it is
-- isolated in this one model (and the one table that reads it), flagged contains_pii.
{{
    config(
        materialized='view',
        tags=['staging', 'users', 'pii'],
        meta={
            'grain': 'one row per user_id',
            'primary_key': ['user_id'],
            'contains_pii': true,
        },
    )
}}

with ranked as (

    -- Same deduplication as stg_users: the latest version of each id.
    select
        *,
        row_number() over (
            partition by id
            order by {{ parse_utc_timestamp('updated_at') }} desc, _dlt_id desc
        ) as version_rank
    from {{ source('raw', 'raw_users') }}

)

select
    id as user_id,
    {{ clean_null('name') }} as contact_name,
    lower({{ clean_null('email') }}) as contact_email
from ranked
where version_rank = 1
