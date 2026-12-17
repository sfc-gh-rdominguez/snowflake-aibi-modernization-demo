-- Build every model straight into the target schema (ANALYTICS), without dbt's <target>_<custom> prefixing.
{% macro generate_schema_name(custom_schema_name, node) -%}
  {{ custom_schema_name or target.schema }}
{%- endmacro %}
