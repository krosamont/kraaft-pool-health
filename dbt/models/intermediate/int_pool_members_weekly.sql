-- Dénominateur du score : qui compte comme « utilisateur du pool » pour une semaine donnée ?
-- Photo au dimanche soir : l'adhésion est ouverte, le compte n'est pas supprimé,
-- le pool existe et n'est pas archivé. Salariés Kraaft et pools internes exclus.
with weeks as (

    select * from {{ ref('int_weeks') }}

),

memberships as (

    select
        user_id,
        pool_id,
        {{ business_date('joined_at') }} as joined_date,
        {{ business_date('left_at') }} as left_date
    from {{ ref('stg_pool_memberships') }}

),

users as (

    select
        user_id,
        {{ business_date('deleted_at') }} as deleted_date
    from {{ ref('stg_users') }}
    where not is_internal

),

pools as (

    select * from {{ ref('stg_pools') }}
    where not is_internal

)

select
    weeks.week_start,
    weeks.week_end,
    memberships.pool_id,
    memberships.user_id
from memberships
inner join users on memberships.user_id = users.user_id
inner join pools on memberships.pool_id = pools.pool_id
cross join weeks
where
    memberships.joined_date <= weeks.week_end
    and (memberships.left_date is null or memberships.left_date > weeks.week_end)
    and (users.deleted_date is null or users.deleted_date > weeks.week_end)
    and pools.created_date <= weeks.week_end
    and (pools.archived_date is null or pools.archived_date > weeks.week_end)
