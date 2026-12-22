-- Use custom schema names exactly as written (e.g. 'metrics'),
-- instead of dbt's default of prefixing them with the target schema ('gold_metrics').
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}