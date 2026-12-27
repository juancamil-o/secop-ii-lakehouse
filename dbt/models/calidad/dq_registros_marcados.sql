-- Records that broke a rule, with the reason. Nothing is deleted: the record stays (with NULL
-- where a value could not be read, thanks to TRY_CAST) and this table says what was wrong.
-- One row per record, rule and run date. severidad: error = the value is unusable;
-- advertencia = usable but suspicious.
with contratos as (
    select * from {{ ref('stg_contratos') }}
),

departamentos as (
    select departamento_norm from {{ ref('dim_departamento') }}
),

marcados as (
    select fecha_corte, 'contratos' as dataset, id_contrato as id_registro, 'CT01' as regla,
        'error' as severidad, 'valor_del_contrato no es un número' as motivo,
        valor_del_contrato_texto as valor_observado
    from contratos
    where nullif(trim(valor_del_contrato_texto), '') is not null and valor_del_contrato is null

    union all
    select fecha_corte, 'contratos', id_contrato, 'CT02', 'advertencia',
        'valor del contrato en cero o negativo', valor_del_contrato_texto
    from contratos
    where valor_del_contrato <= 0

    union all
    select fecha_corte, 'contratos', id_contrato, 'CT03', 'error',
        'fecha_de_firma no es una fecha', fecha_de_firma_texto
    from contratos
    where nullif(trim(fecha_de_firma_texto), '') is not null and fecha_de_firma is null

    union all
    select fecha_corte, 'contratos', id_contrato, 'CT04', 'advertencia',
        'la fecha de fin es anterior a la fecha de inicio', fecha_de_fin_texto
    from contratos
    where fecha_de_fin < fecha_de_inicio

    union all
    select fecha_corte, 'contratos', id_contrato, 'CT05', 'advertencia',
        'sin sector: se reporta como SIN_SECTOR', cast(null as varchar)
    from contratos
    where sector = 'SIN_SECTOR'

    union all
    select c.fecha_corte, 'contratos', c.id_contrato, 'CT06', 'advertencia',
        'departamento sin código DANE (sale como NA en el mapa)', c.departamento
    from contratos as c
    left join departamentos as d
        on d.departamento_norm = {{ secop.normalizar_departamento('c.departamento') }}
    where d.departamento_norm is null

    union all
    select fecha_corte, 'contratos', cast(null as varchar), 'CT07', 'error',
        'registro sin id_contrato', cast(null as varchar)
    from contratos
    where id_contrato is null

    union all
    select fecha_corte, 'contratos', id_contrato, 'CT08', 'error',
        'dias_adicionados no es un número', dias_adicionados_texto
    from contratos
    where nullif(trim(dias_adicionados_texto), '') is not null and dias_adicionados is null

    union all
    select fecha_corte, 'adiciones', id_evento, 'EV01', 'error',
        'evento sin id_contrato', cast(null as varchar)
    from {{ ref('stg_adiciones') }}
    where id_contrato is null

    union all
    select fecha_corte, 'adiciones', id_evento, 'EV02', 'error',
        'fecharegistro no es una fecha', fecha_registro_texto
    from {{ ref('stg_adiciones') }}
    where nullif(trim(fecha_registro_texto), '') is not null and fecha_registro is null

    union all
    select fecha_corte, 'modificaciones', id_evento, 'MD01', 'error',
        'valor_modificacion no es un número', valor_despues_texto
    from {{ ref('stg_modificaciones') }}
    where nullif(trim(valor_despues_texto), '') is not null and valor_despues is null

    union all
    select fecha_corte, 'modificaciones', id_evento, 'MD02', 'error',
        'fecha_de_aprobacion no es una fecha', fecha_aprobacion_texto
    from {{ ref('stg_modificaciones') }}
    where nullif(trim(fecha_aprobacion_texto), '') is not null and fecha_aprobacion is null

    union all
    select fecha_corte, 'modificaciones', id_evento, 'MD03', 'advertencia',
        'modificación vigente sin el valor del contrato después del cambio', cast(null as varchar)
    from {{ ref('stg_modificaciones') }}
    where es_efectiva and nullif(trim(valor_despues_texto), '') is null

    union all
    select fecha_corte, 'suspensiones', id_evento, 'SU01', 'error',
        'suspensión sin id_contrato', cast(null as varchar)
    from {{ ref('stg_suspensiones') }}
    where id_contrato is null

    union all
    select fecha_corte, 'suspensiones', id_evento, 'SU02', 'error',
        'fecha_de_creacion no es una fecha', fecha_creacion_texto
    from {{ ref('stg_suspensiones') }}
    where nullif(trim(fecha_creacion_texto), '') is not null and fecha_creacion is null

    union all
    -- The source says "adición" but the version it produced did not raise the value.
    select cast(h.fecha_cambio as date), 'historial', h.id_cambio, 'HI01', 'advertencia',
        'la fuente dice adición en el valor pero el valor no subió',
        {{ secop.numero_texto('h.valor_antes') }} || ' -> ' || {{ secop.numero_texto('h.valor_despues') }}
    from {{ ref('historial_cambios') }} as h
    where h.tipo_fuente = 'Adicion en el valor'
        and h.version_despues is not null
        and h.delta_valor <= 0
)

select * from marcados
