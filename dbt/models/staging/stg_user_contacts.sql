-- Name and email of each user (latest version), for the CS contact only.
-- Kept apart from stg_users on purpose: the score needs no personal data, so it is isolated
-- here, flagged contains_pii, and never copied into a snapshot.
{{
    config(
        materialized='view',
        tags=['staging'],
        meta={
            'grain': 'one row per user_id',
            'primary_key': ['user_id'],
            'contains_pii': true,
        },
    )
}}

with ranked as (

    select
        id,
        name,
        email,
        row_number() over (
            partition by id
            order by safe_cast(`updatedAt` as timestamp) desc, _dlt_id desc
        ) as version_rank
    from {{ source('raw', 'raw_users') }}

)

select
    id as user_id,
    -- The export writes "null", "NULL" or nothing for a missing value.
    if(lower(trim(name)) in ('', 'null'), null, trim(name)) as contact_name,
    if(lower(trim(email)) in ('', 'null'), null, lower(trim(email))) as contact_email
from ranked
where version_rank = 1
