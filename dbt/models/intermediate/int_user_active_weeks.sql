-- Numérateur du score : les semaines où un user a ouvert l'accueil au moins une fois.
-- Les events n'ont pas de pool : un user membre de 2 pools est compté actif dans les 2.
select distinct
    user_id,
    {{ week_start(business_date('occurred_at')) }} as week_start
from {{ ref('stg_events') }}
where event_name = '{{ var("health_event_name") }}'
