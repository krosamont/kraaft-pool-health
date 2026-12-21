{# La règle du CS, à un seul endroit. Seuils inclus : 80 % pile = vert, 50 % pile = orange. #}
{% macro health_status(rate) -%}
    case
        when {{ rate }} >= {{ var('green_threshold') }} then 'vert'
        when {{ rate }} >= {{ var('orange_threshold') }} then 'orange'
        else 'rouge'
    end
{%- endmacro %}

{% macro health_rank(status) -%}
    case {{ status }} when 'vert' then 3 when 'orange' then 2 when 'rouge' then 1 end
{%- endmacro %}
