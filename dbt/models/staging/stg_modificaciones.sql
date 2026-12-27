-- Modifications with the contract's value, extra days and end date AFTER each change.
-- Values are cumulative: valor_despues is the new total, not the amount added.
with fuente as (
    select * from {{ source('silver', 'modificaciones') }}
),

tipado as (
    select
        nullif(trim(identificador_modificacion), '') as id_evento,
        nullif(trim(id_contrato), '') as id_contrato,
        nullif(trim(estado_modificacion), '') as estado_modificacion,
        -- Only these states mean the change took effect. Cancelled or rejected ones never did.
        coalesce(trim(estado_modificacion) in ('Publicado', 'Aprobado'), false) as es_efectiva,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecha_creacion')) }} as fecha_creacion,
        fecha_de_aprobacion as fecha_aprobacion_texto,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecha_de_aprobacion')) }} as fecha_aprobacion,
        valor_modificacion as valor_despues_texto,
        {{ secop.a_numero('valor_modificacion') }} as valor_despues,
        {{ secop.a_numero('dias_extendidos') }} as dias_adicionados_despues,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecha_inicio_contrato')) }} as fecha_inicio_contrato,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecha_fin_contrato')) }} as fecha_fin_despues,
        nullif(trim(proposito_modificacion), '') as proposito_modificacion,
        nullif(trim(descripcion), '') as descripcion,
        {{ secop.a_numero('numero_version') }} as numero_version,
        {{ secop.a_timestamp('portal_actualizado_en') }} as portal_actualizado_en,
        {{ secop.a_fecha('fecha_corte') }} as fecha_corte
    from fuente
),

numerado as (
    select
        *,
        row_number() over (
            partition by id_evento
            order by portal_actualizado_en desc nulls last, fecha_corte desc
        ) as n
    from tipado
)

select
    id_evento,
    id_contrato,
    estado_modificacion,
    es_efectiva,
    fecha_creacion,
    fecha_aprobacion_texto,
    fecha_aprobacion,
    valor_despues_texto,
    valor_despues,
    dias_adicionados_despues,
    fecha_inicio_contrato,
    fecha_fin_despues,
    proposito_modificacion,
    descripcion,
    numero_version,
    portal_actualizado_en,
    fecha_corte
from numerado
where n = 1
