{#
  Turn a rate change (in points) into a word CS can read.
  - holiday: August site-closure week, not interpreted
  - not enough history: not enough normal weeks before to compare
  - declining / improving: a change of at least trend_threshold (5 points); otherwise stable
  The threshold avoids flagging a pool that loses 1 point by chance.
#}
{% macro trend_label(change, is_holiday) -%}
    case
        when {{ is_holiday }} then 'holiday'
        when {{ change }} is null then 'not enough history'
        when {{ change }} <= -{{ var('trend_threshold') }} then 'declining'
        when {{ change }} >= {{ var('trend_threshold') }} then 'improving'
        else 'stable'
    end
{%- endmacro %}
