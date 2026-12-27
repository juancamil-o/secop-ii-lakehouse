-- Change events from the three event datasets, with the change types each event states.
-- Rule order: the source type wins when it is specific ("Cesion", "Suspensión"...). Generic
-- types ("Modificacion General", "No definido", or no type) are read from the text.
with adiciones as (
    select * from {{ ref('stg_adiciones') }}
),

modificaciones as (
    select * from {{ ref('stg_modificaciones') }}
),

-- Adiciones and Modificaciones describe the same modification with the same id: one event.
modificaciones_unidas as (
    select
        coalesce(a.id_evento, m.id_evento) as id_evento,
        coalesce(a.id_contrato, m.id_contrato) as id_contrato,
        coalesce(m.fecha_aprobacion, a.fecha_registro, m.fecha_creacion) as fecha_evento,
        case
            when a.id_evento is not null and m.id_evento is not null then 'adiciones+modificaciones'
            when a.id_evento is not null then 'adiciones'
            else 'modificaciones'
        end as fuente,
        a.tipo_fuente,
        nullif(concat_ws(' | ', a.descripcion, m.proposito_modificacion), '') as descripcion,
        upper(concat_ws(' | ', a.descripcion, m.proposito_modificacion, m.descripcion)) as texto,
        m.id_evento is not null as trae_estado,
        m.valor_despues,
        cast(m.fecha_fin_despues as date) as fecha_fin_despues
    from adiciones as a
    full outer join modificaciones as m
        on a.id_evento = m.id_evento
    -- A cancelled or rejected modification never happened.
    where m.id_evento is null or m.es_efectiva
),

suspensiones as (
    select
        id_evento,
        id_contrato,
        coalesce(fecha_aprobacion, fecha_creacion) as fecha_evento,
        'suspensiones' as fuente,
        tipo_fuente,
        proposito as descripcion,
        upper(coalesce(proposito, '')) as texto,
        false as trae_estado,
        cast(null as double) as valor_despues,
        cast(null as date) as fecha_fin_despues
    from {{ ref('stg_suspensiones') }}
),

eventos as (
    select * from modificaciones_unidas
    union all
    select * from suspensiones
),

base as (
    select
        *,
        coalesce(tipo_fuente in ('Modificacion General', 'No definido'), true) as es_generico
    from eventos
    where id_contrato is not null
        and fecha_evento is not null
),

banderas as (
    select
        *,
        coalesce(tipo_fuente = 'Adicion en el valor', false)
            or (es_generico and {{ secop.coincide('texto', secop.patron('adicion')) }})
            as es_adicion,
        coalesce(tipo_fuente = 'Reduccion en el valor', false)
            or (es_generico and {{ secop.coincide('texto', secop.patron('reduccion')) }})
            as es_reduccion,
        coalesce(tipo_fuente = 'Extension', false)
            or (es_generico and {{ secop.coincide('texto', secop.patron('prorroga')) }})
            as es_prorroga,
        false as es_reduccion_plazo,
        coalesce(tipo_fuente in ('Suspensión', 'Suspension'), false)
            or (es_generico
                and {{ secop.coincide('texto', secop.patron('suspension')) }}
                and not {{ secop.coincide('texto', secop.patron('reanudacion')) }})
            as es_suspension,
        coalesce(tipo_fuente in ('Reactivación', 'Reanudacion'), false)
            or (es_generico and {{ secop.coincide('texto', secop.patron('reanudacion')) }})
            as es_reanudacion,
        coalesce(tipo_fuente = 'Cesion', false)
            or (es_generico and {{ secop.coincide('texto', secop.patron('cesion')) }})
            as es_cesion,
        es_generico and {{ secop.coincide('texto', secop.patron('terminacion_anticipada')) }}
            as es_terminacion_anticipada,
        coalesce(tipo_fuente in ('Conclusion', 'Expiracion'), false)
            or (es_generico
                and {{ secop.coincide('texto', secop.patron('terminacion')) }}
                and not {{ secop.coincide('texto', secop.patron('terminacion_anticipada')) }})
            as es_terminacion,
        es_generico and {{ secop.coincide('texto', secop.patron('liquidacion')) }}
            as es_liquidacion
    from base
),

etiquetados as (
    select
        *,
        {{ secop.etiqueta_cambio(vacio='null') }} as tipo_evento
    from banderas
)

select
    id_evento,
    id_contrato,
    fecha_evento,
    fuente,
    tipo_fuente,
    descripcion,
    trae_estado,
    valor_despues,
    fecha_fin_despues,
    es_generico,
    es_adicion,
    es_reduccion,
    es_prorroga,
    es_reduccion_plazo,
    es_suspension,
    es_reanudacion,
    es_cesion,
    es_terminacion_anticipada,
    es_terminacion,
    es_liquidacion,
    tipo_evento,
    nullif(concat_ws('; ',
        case when not es_generico then 'tipo en la fuente: ' || tipo_fuente end,
        case when es_generico and tipo_evento is not null then 'el texto menciona: ' || tipo_evento end
    ), '') as regla_evento
from etiquetados
