-- Each event placed on its contract's timeline:
--   version_asociada : the version the event produced (the state after it), when it is known
--   version_vigente  : the version in force before it (the state before the change)
-- A published modification is linked to the state it produced by its id. Any other event
-- explains a change seen later in the daily snapshots: from a few minutes before the event
-- (the two systems' clocks differ) to a few days after it (approval comes after registration;
-- in the real data the median gap is about two days). A change of the same type is preferred.
{%- set desfase = var('minutos_desfase') %}
{%- set espera = var('dias_espera_cambio') %}

with eventos as (
    select * from {{ ref('int_eventos') }}
),

versiones as (
    select * from {{ ref('int_versiones_base') }}
),

por_id as (
    select
        e.id_evento,
        v.version
    from eventos as e
    inner join versiones as v
        on v.id_contrato = e.id_contrato
        and v.id_evento_estado = e.id_evento
),

candidatas as (
    select
        e.id_evento,
        v.version,
        row_number() over (
            partition by e.id_evento
            order by
                case
                    when (e.es_adicion and v.dif_adicion)
                        or (e.es_reduccion and v.dif_reduccion)
                        or (e.es_prorroga and v.dif_prorroga)
                        or (e.es_suspension and v.dif_suspension)
                        or (e.es_reanudacion and v.dif_reanudacion)
                        or (e.es_cesion and v.dif_cesion)
                        or ((e.es_terminacion or e.es_terminacion_anticipada)
                            and (v.dif_terminacion or v.dif_terminacion_anticipada))
                    then 0
                    else 1
                end,
                v.valido_desde
        ) as n
    from eventos as e
    inner join versiones as v
        on v.id_contrato = e.id_contrato
        -- Only snapshot versions: a modification version is explained by its own modification.
        and v.fuente_estado = 'foto_diaria'
        and v.version > 1
        and v.valido_desde >= e.fecha_evento - interval '{{ desfase }}' minute
        and v.valido_desde <= e.fecha_evento + interval '{{ espera }}' day
),

por_tiempo as (
    select id_evento, version
    from candidatas
    where n = 1
),

en_fecha as (
    select
        e.id_evento,
        v.version
    from eventos as e
    inner join versiones as v
        on v.id_contrato = e.id_contrato
        and v.valido_desde < e.fecha_evento
        and (v.valido_hasta is null or e.fecha_evento <= v.valido_hasta)
),

unidos as (
    select
        e.*,
        coalesce(pi.version, pt.version) as version_asociada,
        case
            when pi.version is not null then 'por_id'
            when pt.version is not null then 'por_tiempo'
        end as como_se_asocio,
        f.version as version_en_fecha
    from eventos as e
    left join por_id as pi
        on pi.id_evento = e.id_evento
    left join por_tiempo as pt
        on pt.id_evento = e.id_evento
    left join en_fecha as f
        on f.id_evento = e.id_evento
),

con_vigente as (
    select
        *,
        case
            when version_asociada is not null then nullif(version_asociada - 1, 0)
            else version_en_fecha
        end as version_vigente
    from unidos
),

-- When the event brings the contract values (a published modification), adición, reducción
-- and prórroga are read from the values: the text says what was asked, the values what changed.
-- Text is still used for what the values cannot show (cesión, suspensión, terminación...).
ajustados as (
    select
        c.*,
        -- Not for the first version of a contract: there is no earlier value to compare with.
        c.trae_estado
            and not coalesce(c.como_se_asocio = 'por_id' and c.version_asociada = 1, false)
            as valores_mandan,
        coalesce(va.dif_adicion, false) as v_adicion,
        coalesce(va.dif_reduccion, false) as v_reduccion,
        coalesce(va.dif_prorroga, false) as v_prorroga,
        vv.fecha_fin as fecha_fin_vigente
    from con_vigente as c
    left join versiones as va
        on va.id_contrato = c.id_contrato
        and va.version = c.version_asociada
        and c.como_se_asocio = 'por_id'
    left join versiones as vv
        on vv.id_contrato = c.id_contrato
        and vv.version = c.version_vigente
),

final as (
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
        case when valores_mandan then v_adicion else es_adicion end as es_adicion,
        case when valores_mandan then v_reduccion else es_reduccion end as es_reduccion,
        case when valores_mandan then v_prorroga else es_prorroga end as es_prorroga,
        es_reduccion_plazo,
        es_suspension,
        es_reanudacion,
        es_cesion,
        es_terminacion_anticipada,
        es_terminacion,
        es_liquidacion,
        valores_mandan,
        regla_evento,
        version_asociada,
        como_se_asocio,
        version_vigente,
        fecha_fin_vigente
    from ajustados
)

select
    *,
    {{ secop.etiqueta_cambio(vacio='null') }} as tipo_evento
from final
