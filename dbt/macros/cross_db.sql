{#
  Petites macros pour que les mêmes modèles tournent sur BigQuery (cible du rendu)
  et sur DuckDB (développement local, sans accès cloud).
#}

{# 'null', 'NULL' et '' des exports manuels -> vrai NULL #}
{% macro clean_null(col) -%}
    case when trim({{ col }}) = '' or lower(trim({{ col }})) = 'null' then null else trim({{ col }}) end
{%- endmacro %}

{#
  Texte ISO 8601 -> timestamp UTC. Trois formats coexistent dans l'API :
  '...Z', '...+02:00' et sans fuseau. Sans fuseau = UTC (vérifié : l'écart avec
  updatedAt, toujours en Z, est alors de quelques secondes comme pour les autres).
#}
{% macro parse_utc_timestamp(col) -%}
    {%- if target.type == 'bigquery' -%}
        safe_cast({{ clean_null(col) }} as timestamp)
    {%- else -%}
        try_cast(
            case
                when regexp_matches({{ clean_null(col) }}, '(Z|[+-][0-9]{2}:[0-9]{2})$') then {{ clean_null(col) }}
                else {{ clean_null(col) }} || 'Z'
            end as timestamptz
        )
    {%- endif -%}
{%- endmacro %}

{# timestamp UTC -> date calendaire dans le fuseau métier #}
{% macro business_date(col) -%}
    {%- if target.type == 'bigquery' -%}
        date({{ col }}, '{{ var("business_timezone") }}')
    {%- else -%}
        cast({{ col }} at time zone '{{ var("business_timezone") }}' as date)
    {%- endif -%}
{%- endmacro %}

{# date -> lundi de sa semaine #}
{% macro week_start(col) -%}
    {%- if target.type == 'bigquery' -%}
        date_trunc({{ col }}, week(monday))
    {%- else -%}
        cast(date_trunc('week', {{ col }}) as date)
    {%- endif -%}
{%- endmacro %}

{% macro add_days(col, n) -%}
    cast({{ dbt.dateadd('day', n, col) }} as date)
{%- endmacro %}
