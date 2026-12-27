-- Each event placed on its contract's timeline:
--   version_vigente  : the version in force when the event happened (the state before it)
--   version_asociada : the version the event produced (the state after it), when it is known
with eventos as (
    select * from {{ ref('int_eventos') }}
),

versiones as (
    select id_contrato, version, valido_desde, valido_hasta, id_evento_estado, fecha_fin
    from {{ ref('int_versiones_base') }}
),

-- A published modification produced exactly one state, so it is linked by id.
por_id as (
    select
        e.id_evento,
        v.version
    from eventos as e
    inner join versiones as v
        on v.id_contrato = e.id_contrato
        and v.id_evento_estado = e.id_evento
),

-- The state before the event: the version whose time span contains it.
vigente as (
    select
        e.id_evento,
        v.version,
        v.valido_hasta,
        v.fecha_fin
    from eventos as e
    inner join versiones as v
        on v.id_contrato = e.id_contrato
        and v.valido_desde < e.fecha_evento
        and (v.valido_hasta is null or e.fecha_evento <= v.valido_hasta)
)

select
    e.*,
    vg.version as version_vigente,
    vg.fecha_fin as fecha_fin_vigente,
    case
        when pi.version is not null then pi.version
        -- Events that carry no values (adiciones without a modification row yet, suspensions)
        -- explain the next change seen in the snapshots.
        when not e.trae_estado and vg.valido_hasta is not null then vg.version + 1
    end as version_asociada
from eventos as e
left join por_id as pi
    on pi.id_evento = e.id_evento
left join vigente as vg
    on vg.id_evento = e.id_evento
