-- Suspensions and restarts. The dataset has no event id, so one is built from the contract,
-- the type and the creation time. The same suspension can appear with several approval times:
-- the last approval is kept.
with fuente as (
    select * from {{ source('silver', 'suspensiones') }}
),

tipado as (
    select
        'SUSP-' || {{ dbt.hash(
            "coalesce(trim(id_contrato), '') || '|' || coalesce(trim(tipo), '') || '|' || coalesce(fecha_de_creacion, '')"
        ) }} as id_evento,
        nullif(trim(id_contrato), '') as id_contrato,
        nullif(trim(tipo), '') as tipo_fuente,
        fecha_de_creacion as fecha_creacion_texto,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecha_de_creacion')) }} as fecha_creacion,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecha_de_aprobacion')) }} as fecha_aprobacion,
        nullif(trim(proposito_de_la_modificacion), '') as proposito,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecha_de_fin_del_contrato')) }} as fecha_fin_contrato,
        {{ secop.a_timestamp('portal_actualizado_en') }} as portal_actualizado_en,
        {{ secop.a_fecha('fecha_corte') }} as fecha_corte
    from fuente
),

numerado as (
    select
        *,
        row_number() over (
            partition by id_evento
            order by fecha_aprobacion desc nulls last, portal_actualizado_en desc nulls last
        ) as n
    from tipado
)

select
    id_evento,
    id_contrato,
    tipo_fuente,
    fecha_creacion_texto,
    fecha_creacion,
    fecha_aprobacion,
    proposito,
    fecha_fin_contrato,
    portal_actualizado_en,
    fecha_corte
from numerado
where n = 1
