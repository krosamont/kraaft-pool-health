{# CS rule. Thresholds are inclusive (exactly 80% = green), set in dbt_project.yml. #}
{% macro health_status(rate) -%}
    case
        when {{ rate }} >= {{ var('green_threshold') }} then 'green'
        when {{ rate }} >= {{ var('orange_threshold') }} then 'orange'
        else 'red'
    end
{%- endmacro %}

{# Rank of a colour, to compare two weeks. #}
{% macro health_rank(status) -%}
    case {{ status }} when 'green' then 3 when 'orange' then 2 when 'red' then 1 end
{%- endmacro %}
