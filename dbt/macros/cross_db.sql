{# The few functions that differ between BigQuery (target) and DuckDB (local). #}

{# '', 'null' and 'NULL' from the manual exports -> NULL. #}
{% macro clean_null(col) -%}
    case when trim({{ col }}) = '' or lower(trim({{ col }})) = 'null' then null else trim({{ col }}) end
{%- endmacro %}

{#
  ISO 8601 text -> UTC timestamp. The API mixes '...Z', '...+02:00' and dates with no offset.
  No offset = UTC: the gap with updatedAt is then ~2 s, as for other events, versus 2 h if
  they were read as Paris time.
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

{# UTC timestamp -> date in the business time zone (Europe/Paris). #}
{% macro business_date(col) -%}
    {%- if target.type == 'bigquery' -%}
        date({{ col }}, '{{ var("business_timezone") }}')
    {%- else -%}
        cast({{ col }} at time zone '{{ var("business_timezone") }}' as date)
    {%- endif -%}
{%- endmacro %}

{# Date -> Monday of its week. #}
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
