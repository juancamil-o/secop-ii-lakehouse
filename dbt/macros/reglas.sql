{#
  Business rules used by several models. Kept here so each rule is written once.
#}

{# Contract states grouped by what matters for change tracking. #}
{% macro grupo_estado(columna) -%}
case
    when {{ columna }} is null then null
    when {{ columna }} = 'Suspendido' then 'suspendido'
    when lower({{ columna }}) = 'cedido' then 'cedido'
    when lower({{ columna }}) in ('terminado', 'cerrado') then 'terminado'
    when lower({{ columna }}) = 'cancelado' then 'cancelado'
    else 'activo'
end
{%- endmacro %}

{# Department name -> comparable key (same steps as the original Athena view):
   no accents, punctuation as spaces, upper case, single spaces, "D C" -> "DC". #}
{% macro normalizar_departamento(columna) -%}
{%- set limpio = "upper(translate(coalesce(nullif(trim(" ~ columna ~ "), ''), 'SIN_DEPARTAMENTO'), 'ÁÉÍÓÚÜÑáéíóúüñ.,()-/', 'AEIOUUNaeiouun      '))" -%}
{%- set un_espacio = "trim(" ~ secop.reemplazar_todo(limpio, '\\s+', ' ') ~ ")" -%}
{{ secop.reemplazar_todo(un_espacio, ' D C$', ' DC') }}
{%- endmacro %}

{#
  Text patterns for events whose source type is generic ("Modificacion General", "No definido").
  The text is upper-cased first. Patterns work in Trino (Java regex) and DuckDB (RE2).
#}
{% macro patron(tipo) -%}
{%- set patrones = {
    'adicion': 'ADICI',
    'reduccion': 'REDUCCI[OÓ]N|DISMINUCI[OÓ]N|DISMINUIR',
    'prorroga': 'PR[OÓ]RR?OG|AMPLIACI[OÓ]N DEL PLAZO|AMPLIAR EL PLAZO',
    'cesion': 'CESI[OÓ]N|CESIONARIO|CEDENTE',
    'suspension': 'SUSPENSI[OÓ]N|SUSPENDER',
    'reanudacion': 'REANUD|REINICI|REACTIV',
    'terminacion_anticipada': 'TERMINACI[OÓ]N ANTICIPADA|TERMINAR ANTICIPADAMENTE|TERMINADO ANTICIPADAMENTE|TERMINACI[OÓ]N (BILATERAL|UNILATERAL|POR MUTUO ACUERDO|DE MUTUO ACUERDO)',
    'terminacion': 'TERMINACI[OÓ]N|CIERRE|CERRAR EL EXPEDIENTE',
    'liquidacion': 'LIQUIDACI',
} -%}
{{ return(patrones[tipo]) }}
{%- endmacro %}

{# The change types, in the order used to build labels like "adicion+prorroga". #}
{% macro tipos_cambio() -%}
{{ return(['adicion', 'reduccion', 'prorroga', 'reduccion_plazo', 'suspension', 'reanudacion',
           'cesion', 'terminacion_anticipada', 'terminacion', 'liquidacion']) }}
{%- endmacro %}

{# "adicion+prorroga" from boolean columns named es_<tipo>, with a fallback label. #}
{% macro etiqueta_cambio(prefijo='', vacio="'otro'") -%}
coalesce(nullif(concat_ws('+'
{%- for tipo in secop.tipos_cambio() %},
    case when {{ prefijo }}es_{{ tipo }} then '{{ tipo }}' end
{%- endfor %}
), ''), {{ vacio }})
{%- endmacro %}
