-- Purchase processes, only used to estimate the initial value of a contract that the pipeline
-- did not see on its signing day.
with fuente as (
    select * from {{ source('silver', 'procesos') }}
),

tipado as (
    select
        nullif(trim(id_del_proceso), '') as id_del_proceso,
        nullif(trim(id_del_portafolio), '') as id_del_portafolio,
        nullif(trim(id_contrato), '') as id_contrato,
        {{ secop.a_numero('precio_base') }} as precio_base,
        {{ secop.a_numero('valor_total_adjudicacion') }} as valor_total_adjudicacion,
        nullif(trim(modalidad_de_contratacion), '') as modalidad_de_contratacion,
        {{ secop.a_timestamp('fecha_de_publicacion_del') }} as fecha_publicacion,
        nullif(trim(adjudicado), '') as adjudicado,
        nullif(trim(estado_del_procedimiento), '') as estado_del_procedimiento,
        {{ secop.a_numero('numero_de_lotes') }} as numero_de_lotes,
        {{ secop.a_fecha('fecha_corte') }} as fecha_corte
    from fuente
),

numerado as (
    select
        *,
        row_number() over (partition by id_del_proceso order by fecha_corte desc) as n
    from tipado
)

select
    id_del_proceso,
    id_del_portafolio,
    id_contrato,
    precio_base,
    valor_total_adjudicacion,
    modalidad_de_contratacion,
    fecha_publicacion,
    adjudicado,
    estado_del_procedimiento,
    numero_de_lotes,
    fecha_corte
from numerado
where n = 1
