-- One row per change of a contract: every event from the sources, the signing day when it was
-- observed, and the changes that only the daily snapshots show (no event explains them yet).
-- Each row says the value and end date before and after, and the rule that classified it.
with versiones as (
    select * from {{ ref('contrato_versiones') }}
),

eventos as (
    select * from {{ ref('int_eventos_en_versiones') }}
),

desde_eventos as (
    select
        e.id_evento as id_cambio,
        e.id_contrato,
        e.fecha_evento as fecha_cambio,
        e.fuente,
        e.tipo_fuente,
        e.descripcion,
        e.version_vigente as version_antes,
        e.version_asociada as version_despues,
        antes.valor as valor_antes,
        coalesce(despues.valor, e.valor_despues, antes.valor) as valor_despues,
        antes.fecha_fin as fecha_fin_antes,
        coalesce(despues.fecha_fin, e.fecha_fin_despues, antes.fecha_fin) as fecha_fin_despues,
        -- A generic event with nothing in its text borrows the reading of its version, but only
        -- when it is the only event of that version (otherwise the change could be another's).
        e.tipo_evento is null and coalesce(despues.eventos_asociados = 1, false) as toma_version,
        {{ secop.termina_antes('e.fecha_evento', 'e.fecha_fin_vigente') }} as antes_del_fin,
        e.es_adicion,
        e.es_reduccion,
        e.es_prorroga,
        e.es_reduccion_plazo,
        e.es_suspension,
        e.es_reanudacion,
        e.es_cesion,
        e.es_terminacion_anticipada,
        e.es_terminacion,
        e.es_liquidacion,
        despues.es_adicion as v_adicion,
        despues.es_reduccion as v_reduccion,
        despues.es_prorroga as v_prorroga,
        despues.es_reduccion_plazo as v_reduccion_plazo,
        despues.es_suspension as v_suspension,
        despues.es_reanudacion as v_reanudacion,
        despues.es_cesion as v_cesion,
        despues.es_terminacion_anticipada as v_terminacion_anticipada,
        despues.es_terminacion as v_terminacion,
        despues.regla as regla_version,
        e.fecha_fin_vigente,
        e.valores_mandan,
        e.regla_evento
    from eventos as e
    left join versiones as antes
        on antes.id_contrato = e.id_contrato
        and antes.version = e.version_vigente
    left join versiones as despues
        on despues.id_contrato = e.id_contrato
        and despues.version = e.version_asociada
),

eventos_clasificados as (
    select
        id_cambio,
        id_contrato,
        fecha_cambio,
        fuente,
        tipo_fuente,
        descripcion,
        version_antes,
        version_despues,
        valor_antes,
        valor_despues,
        fecha_fin_antes,
        fecha_fin_despues,
        es_adicion or (toma_version and coalesce(v_adicion, false)) as es_adicion,
        es_reduccion or (toma_version and coalesce(v_reduccion, false)) as es_reduccion,
        es_prorroga or (toma_version and coalesce(v_prorroga, false)) as es_prorroga,
        es_reduccion_plazo or (toma_version and coalesce(v_reduccion_plazo, false))
            as es_reduccion_plazo,
        es_suspension or (toma_version and coalesce(v_suspension, false)) as es_suspension,
        es_reanudacion or (toma_version and coalesce(v_reanudacion, false)) as es_reanudacion,
        es_cesion or (toma_version and coalesce(v_cesion, false)) as es_cesion,
        es_terminacion_anticipada
            or (es_terminacion and antes_del_fin)
            or (toma_version and coalesce(v_terminacion_anticipada, false))
            as es_terminacion_anticipada,
        (es_terminacion and not antes_del_fin)
            or (toma_version and coalesce(v_terminacion, false)) as es_terminacion,
        es_liquidacion,
        nullif(concat_ws('; ',
            regla_evento,
            case when valores_mandan
                then 'adición, reducción y prórroga leídas de los valores de la modificación' end,
            case when toma_version then 'tipo leído del cambio de valores: ' || regla_version end,
            case when es_terminacion and antes_del_fin
                then 'terminó antes de la fecha de fin vigente (' || cast(fecha_fin_vigente as varchar) || ')'
            end
        ), '') as regla
    from desde_eventos
),

-- The signing, when a daily run saw the contract right after it was signed.
firmas as (
    select
        id_contrato || '#v1' as id_cambio,
        id_contrato,
        valido_desde as fecha_cambio,
        fuente_estado as fuente,
        cast(null as varchar) as tipo_fuente,
        cast(null as varchar) as descripcion,
        cast(null as bigint) as version_antes,
        version as version_despues,
        cast(null as double) as valor_antes,
        valor as valor_despues,
        cast(null as date) as fecha_fin_antes,
        fecha_fin as fecha_fin_despues,
        false as es_adicion,
        false as es_reduccion,
        false as es_prorroga,
        false as es_reduccion_plazo,
        false as es_suspension,
        false as es_reanudacion,
        false as es_cesion,
        false as es_terminacion_anticipada,
        false as es_terminacion,
        false as es_liquidacion,
        'primera foto a pocos días de la firma, sin días adicionados' as regla
    from versiones
    where version = 1 and tipo_cambio = 'firma'
),

-- Changes that only the snapshots show: no source event is linked to the version yet.
solo_fotos as (
    select
        id_contrato || '#v' || cast(version as varchar) as id_cambio,
        id_contrato,
        valido_desde as fecha_cambio,
        fuente_estado as fuente,
        cast(null as varchar) as tipo_fuente,
        cast(null as varchar) as descripcion,
        version - 1 as version_antes,
        version as version_despues,
        valor_anterior as valor_antes,
        valor as valor_despues,
        fecha_fin_anterior as fecha_fin_antes,
        fecha_fin as fecha_fin_despues,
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
        regla
    from versiones
    where version > 1 and eventos_asociados = 0
),

todos as (
    select * from eventos_clasificados
    union all
    select * from firmas
    union all
    select * from solo_fotos
)

select
    t.id_cambio,
    t.id_contrato,
    t.fecha_cambio,
    case
        when t.id_cambio = t.id_contrato || '#v1' then 'firma'
        else {{ secop.etiqueta_cambio(prefijo='t.') }}
    end as tipo_cambio,
    t.fuente,
    t.tipo_fuente,
    t.descripcion,
    t.version_antes,
    t.version_despues,
    t.valor_antes,
    t.valor_despues,
    t.valor_despues - t.valor_antes as delta_valor,
    t.fecha_fin_antes,
    t.fecha_fin_despues,
    date_diff('day', t.fecha_fin_antes, t.fecha_fin_despues) as delta_dias_plazo,
    t.es_adicion,
    t.es_reduccion,
    t.es_prorroga,
    t.es_reduccion_plazo,
    t.es_suspension,
    t.es_reanudacion,
    t.es_cesion,
    t.es_terminacion_anticipada,
    t.es_terminacion,
    t.es_liquidacion,
    t.regla,
    c.nombre_entidad,
    c.departamento,
    c.sector,
    c.modalidad_de_contratacion
from todos as t
left join {{ ref('contratos_actual') }} as c
    on c.id_contrato = t.id_contrato
