-- 1 ligne par event (dernière version connue), noms et dates normalisés.
with source as (

    select * from {{ source('raw', 'raw_events') }}

),

ranked as (

    select
        *,
        row_number() over (
            partition by id
            order by updated_at desc, _dlt_load_id desc
        ) as version_rank
    from source

)

select
    id as event_id,
    user_id,
    -- 'view-home', 'view_home' et 'View-Home' désignent le même event
    lower(replace(trim(name), '_', '-')) as event_name,
    lower(trim(platform)) as platform,
    -- l'API a renommé occuredAt en occurredAt le 24/08/2026 : on lit les deux
    {{ parse_utc_timestamp('coalesce(occurred_at, occured_at)') }} as occurred_at,
    {{ parse_utc_timestamp('updated_at') }} as updated_at
from ranked
where version_rank = 1
