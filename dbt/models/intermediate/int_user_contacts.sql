-- Contact details of the users the score knows: those whose latest version in snap_users is
-- current. Personal data is never put in a snapshot, so names and emails come from staging
-- and are matched to the snapshot here, like every other model reads the latest version.
{{
    config(
        materialized='view',
        tags=['intermediate'],
        meta={
            'grain': 'one row per user_id',
            'primary_key': ['user_id'],
            'contains_pii': true,
        },
    )
}}

select
    contacts.user_id,
    contacts.contact_name,
    contacts.contact_email
from {{ ref('stg_user_contacts') }} as contacts
inner join {{ ref('snap_users') }} as users
    on contacts.user_id = users.user_id
where users.dbt_valid_to is null
