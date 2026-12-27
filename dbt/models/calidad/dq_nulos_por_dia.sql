-- Share of empty (or unreadable) values per run date, dataset and key column. Values are
-- counted after TRY_CAST, so a value that could not be read counts as empty: this is the
-- null-rate KPI the original article recommended watching.
{%- set columnas = {
    'stg_contratos': [
        ('id_contrato', 'id_contrato'),
        ('valor_del_contrato', 'valor_del_contrato'),
        ('fecha_de_firma', 'fecha_de_firma'),
        ('fecha_de_fin', 'fecha_de_fin'),
        ('ultima_actualizacion', 'ultima_actualizacion'),
        ('nombre_entidad', 'nombre_entidad'),
        ('departamento', 'departamento'),
        ('sector', "nullif(sector, 'SIN_SECTOR')"),
        ('modalidad_de_contratacion', "nullif(modalidad_de_contratacion, 'SIN_MODALIDAD')"),
        ('proveedor_hash', 'proveedor_hash'),
    ],
    'stg_adiciones': [
        ('id_contrato', 'id_contrato'),
        ('tipo_fuente', 'tipo_fuente'),
        ('fecha_registro', 'fecha_registro'),
        ('descripcion', 'descripcion'),
    ],
    'stg_modificaciones': [
        ('id_contrato', 'id_contrato'),
        ('fecha_aprobacion', 'fecha_aprobacion'),
        ('valor_despues', 'valor_despues'),
        ('fecha_fin_despues', 'fecha_fin_despues'),
        ('dias_adicionados_despues', 'dias_adicionados_despues'),
    ],
    'stg_suspensiones': [
        ('id_contrato', 'id_contrato'),
        ('fecha_creacion', 'fecha_creacion'),
        ('fecha_aprobacion', 'fecha_aprobacion'),
    ],
} %}

{% for modelo, lista in columnas.items() %}
{%- set outer_last = loop.last %}
{%- for nombre, expresion in lista %}
select
    fecha_corte,
    '{{ modelo[4:] }}' as dataset,
    '{{ nombre }}' as columna,
    count(*) as filas,
    count(*) - count({{ expresion }}) as nulos,
    round(100 * cast(count(*) - count({{ expresion }}) as double) / count(*), 2) as pct_nulos
from {{ ref(modelo) }}
group by fecha_corte
{% if not (loop.last and outer_last) %}union all{% endif %}
{%- endfor %}
{%- endfor %}
