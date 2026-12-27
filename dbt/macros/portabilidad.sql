{#
  The same models run on Athena (Trino SQL) in AWS and on DuckDB locally and in CI.
  These macros hide the few differences between the two engines.
#}

{# Socrata sends dates as text like 2026-12-23T23:46:21.947 (sometimes with a trailing Z). #}
{% macro a_timestamp(columna) -%}
try_cast(replace(replace(cast({{ columna }} as varchar), 'T', ' '), 'Z', '') as timestamp)
{%- endmacro %}

{% macro a_fecha(columna) -%}
cast({{ secop.a_timestamp(columna) }} as date)
{%- endmacro %}

{# TRY_CAST instead of CAST: a bad value becomes NULL and is reported in dq_registros_marcados. #}
{% macro a_numero(columna) -%}
try_cast(trim(cast({{ columna }} as varchar)) as double)
{%- endmacro %}

{# The modification datasets publish UTC; contracts use Colombia time (UTC-5, no DST). #}
{% macro utc_a_colombia(expresion) -%}
({{ expresion }} - interval '5' hour)
{%- endmacro %}

{# Whole number as text, for readable rules: 30293453 instead of 3.0293453E7. #}
{% macro numero_texto(expresion) -%}
cast(cast(round({{ expresion }}) as bigint) as varchar)
{%- endmacro %}

{% macro coincide(texto, patron) -%}
{{ return(adapter.dispatch('coincide', 'secop')(texto, patron)) }}
{%- endmacro %}

{% macro default__coincide(texto, patron) -%}
coalesce(regexp_like({{ texto }}, '{{ patron }}'), false)
{%- endmacro %}

{% macro duckdb__coincide(texto, patron) -%}
coalesce(regexp_matches({{ texto }}, '{{ patron }}'), false)
{%- endmacro %}

{% macro reemplazar_todo(texto, patron, reemplazo) -%}
{{ return(adapter.dispatch('reemplazar_todo', 'secop')(texto, patron, reemplazo)) }}
{%- endmacro %}

{% macro default__reemplazar_todo(texto, patron, reemplazo) -%}
regexp_replace({{ texto }}, '{{ patron }}', '{{ reemplazo }}')
{%- endmacro %}

{% macro duckdb__reemplazar_todo(texto, patron, reemplazo) -%}
regexp_replace({{ texto }}, '{{ patron }}', '{{ reemplazo }}', 'g')
{%- endmacro %}

{# Day reported by the gold views: var fecha_referencia, or D-2 in Colombia at query time. #}
{% macro fecha_referencia() -%}
{%- set fija = var('fecha_referencia', none) -%}
{%- if fija -%}
date '{{ fija }}'
{%- else -%}
{{ adapter.dispatch('hoy_menos_2', 'secop')() }}
{%- endif -%}
{%- endmacro %}

{% macro default__hoy_menos_2() -%}
date_add('day', -2, cast(current_timestamp at time zone 'America/Bogota' as date))
{%- endmacro %}

{% macro duckdb__hoy_menos_2() -%}
cast(current_date - interval 2 day as date)
{%- endmacro %}
