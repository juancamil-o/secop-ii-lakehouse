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

{# An end that comes more than a few days before the end date in force is an early end. #}
{% macro termina_antes(fecha, fecha_fin) -%}
coalesce(date_diff('day', cast({{ fecha }} as date), {{ fecha_fin }}) > {{ var('dias_margen_terminacion') }}, false)
{%- endmacro %}

{#
  Text patterns for events whose source type is generic ("Modificacion General", "No definido").
  The text is upper-cased first. Patterns work in Trino (Java regex) and DuckDB (RE2).
  Inside these Jinja strings '\\b' is the regex word boundary.
  Found in the real descriptions: "ADICIÓN Y PRÓRROGA", "SE TERMINA EL CONTRATO", "INFORME FINAL",
  "SE LIQUIDA", "TERMINAR DE COMÚN ACUERDO", and codes like "ADI NO. 1 PRO NO. 1".
  "ADICIONAL" alone is left out on purpose: it is often "obligaciones adicionales".
#}
{% macro patron(tipo) -%}
{%- set patrones = {
    'adicion': 'ADICI[OÓ]N(ES)?\\b|ADICIONA[RN]?\\b|ADICIONAD[OA]|\\bADI NO\\b',
    'reduccion': 'REDUCCI[OÓ]N|REDUCIR|DISMINUCI[OÓ]N|DISMINUIR',
    'prorroga': 'PR[OÓ]RR?OG|AMPLIA[A-ZÁÉÍÓÚ]* (DEL |EL |DE |EN )?(PLAZO|T[EÉ]RMINO|TIEMPO)|\\bPRO NO\\b',
    'cesion': 'CESI[OÓ]N|CESIONARIO|CEDENTE',
    'suspension': 'SUSPENSI[OÓ]N|SUSPEND',
    'reanudacion': 'REANUD|REINICI|REACTIV',
    'terminacion_anticipada': 'TERMINACI[OÓ]N ANTICIPADA|ANTICIPADA DEL CONTRATO|TERMIN[A-Z]* ANTICIPADAMENTE|TERMIN[A-Z]* (DE |POR )?(COM[UÚ]N|MUTUO) ACUERDO|TERMINACI[OÓ]N (BILATERAL|UNILATERAL)',
    'terminacion': 'TERMINACI[OÓ]N|TERMIN(A|AR|ADO|ADA)\\b|FINALIZ|CIERRE|CERRAR EL EXPEDIENTE|(ACTA|INFORME|RECIBO) FINAL',
    'liquidacion': 'LIQUIDACI|LIQUID(A|AR|ADO|ADA)\\b',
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
