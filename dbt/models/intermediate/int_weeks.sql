-- Les semaines COMPLÈTES à scorer (lundi -> dimanche, heure de Paris).
-- La semaine en cours est exclue : un score sur 2 jours ferait passer tout le monde en rouge.
-- « En cours » se lit sur la fraîcheur des données (dernier updated_at chargé), pas sur
-- l'horloge : si l'ingestion s'arrête, on ne fabrique pas de semaines vides toutes rouges.
with spine as (

    {{ dbt_utils.date_spine(
        datepart="week",
        start_date="cast('" ~ var('first_week') ~ "' as date)",
        end_date=add_days('current_date', 7)
    ) }}

),

freshness as (

    select {{ week_start(business_date('max(updated_at)')) }} as current_week_start
    from {{ ref('stg_events') }}

)

select
    cast(spine.date_week as date) as week_start,
    {{ add_days('spine.date_week', 6) }} as week_end
from spine
cross join freshness
where cast(spine.date_week as date) < freshness.current_week_start
