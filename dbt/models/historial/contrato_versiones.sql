-- Every version of every contract (slowly changing dimension, type 2):
-- valido_desde / valido_hasta / es_actual, the values of the version and of the one before,
-- and the type of change that created it. A change type is set when the values show it
-- (the value went up -> adición) or when a source event linked to the version says so.
with base as (
    select * from {{ ref('int_versiones_base') }}
),

eventos as (
    select
        id_contrato,
        version_asociada as version,
        count(*) as eventos_asociados,
        bool_or(es_adicion) as ev_adicion,
        bool_or(es_reduccion) as ev_reduccion,
        bool_or(es_prorroga) as ev_prorroga,
        bool_or(es_suspension) as ev_suspension,
        bool_or(es_reanudacion) as ev_reanudacion,
        bool_or(es_cesion) as ev_cesion,
        -- "Conclusion" before the end date in force is an early termination.
        bool_or(
            es_terminacion_anticipada
            or (es_terminacion and coalesce(cast(fecha_evento as date) < fecha_fin_vigente, false))
        ) as ev_terminacion_anticipada,
        bool_or(es_terminacion) as ev_terminacion,
        bool_or(es_liquidacion) as ev_liquidacion
    from {{ ref('int_eventos_en_versiones') }}
    where version_asociada is not null
    group by 1, 2
),

unidas as (
    select
        b.*,
        coalesce(e.eventos_asociados, 0) as eventos_asociados,
        b.dif_adicion or coalesce(e.ev_adicion, false) as es_adicion,
        b.dif_reduccion or coalesce(e.ev_reduccion, false) as es_reduccion,
        b.dif_prorroga or coalesce(e.ev_prorroga, false) as es_prorroga,
        b.dif_reduccion_plazo as es_reduccion_plazo,
        b.dif_suspension or coalesce(e.ev_suspension, false) as es_suspension,
        b.dif_reanudacion or coalesce(e.ev_reanudacion, false) as es_reanudacion,
        b.dif_cesion or coalesce(e.ev_cesion, false) as es_cesion,
        b.dif_terminacion_anticipada or coalesce(e.ev_terminacion_anticipada, false)
            as es_terminacion_anticipada,
        coalesce(e.ev_liquidacion, false) as es_liquidacion,
        b.dif_terminacion or coalesce(e.ev_terminacion, false) as terminacion_cualquiera
    from base as b
    left join eventos as e
        on e.id_contrato = b.id_contrato
        and e.version = b.version
),

final as (
    select
        *,
        terminacion_cualquiera and not es_terminacion_anticipada as es_terminacion
    from unidas
)

select
    id_contrato,
    version,
    valido_desde,
    valido_hasta,
    valido_hasta is null as es_actual,
    case
        when version = 1 and {{ secop.etiqueta_cambio(vacio='null') }} is null then
            case
                when fuente_estado = 'foto_diaria'
                    and coalesce(dias_adicionados, 0) = 0
                    and fecha_de_firma is not null
                    and date_diff('day', cast(fecha_de_firma as date), cast(valido_desde as date))
                        <= {{ var('dias_tolerancia_firma') }}
                then 'firma'
                else 'primera_observacion'
            end
        else {{ secop.etiqueta_cambio() }}
    end as tipo_cambio,
    fuente_estado,
    id_evento_estado,
    valor,
    valor_anterior,
    valor - valor_anterior as delta_valor,
    fecha_fin,
    fecha_fin_anterior,
    date_diff('day', fecha_fin_anterior, fecha_fin) as delta_dias_plazo,
    dias_adicionados,
    estado,
    estado_grupo,
    proveedor_hash,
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
    eventos_asociados,
    nullif(concat_ws('; ',
        regla_valores,
        case when eventos_asociados > 0
            then cast(eventos_asociados as varchar) || ' evento(s) de la fuente, ver historial_cambios'
        end
    ), '') as regla
from final
