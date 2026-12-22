{#
  Coalesce the candidate columns that exist in a relation, in order.

  Used where a source field was renamed: raw keeps both columns (ingestion never renames),
  and the list of names lives in dbt_project.yml. A name missing from the table (for
  example the old one, after a full reload from an API that no longer sends it) is skipped
  instead of breaking the model.
#}
{% macro coalesce_columns(relation, candidates) -%}
    {%- if execute -%}
        {%- set existing = adapter.get_columns_in_relation(relation) | map(attribute='name') | map('lower') | list -%}
        {%- set present = [] -%}
        {%- for name in candidates if name | lower in existing -%}
            {%- do present.append(name) -%}
        {%- endfor -%}
    {%- else -%}
        {%- set present = candidates -%}
    {%- endif -%}
    {%- if present | length == 0 -%}
        cast(null as {{ dbt.type_string() }})
    {%- elif present | length == 1 -%}
        {{ present[0] }}
    {%- else -%}
        coalesce({{ present | join(', ') }})
    {%- endif -%}
{%- endmacro %}
