-- Change events from "SECOP II - Adiciones". The identificador (CO1.CTRMOD...) is the same id
-- as identificador_modificacion in the modifications dataset, so both can be joined.
with fuente as (
    select * from {{ source('silver', 'adiciones') }}
),

tipado as (
    select
        nullif(trim(identificador), '') as id_evento,
        nullif(trim(id_contrato), '') as id_contrato,
        nullif(trim(tipo), '') as tipo_fuente,
        nullif(trim(descripcion), '') as descripcion,
        fecharegistro as fecha_registro_texto,
        {{ secop.utc_a_colombia(secop.a_timestamp('fecharegistro')) }} as fecha_registro,
        {{ secop.a_timestamp('portal_actualizado_en') }} as portal_actualizado_en,
        {{ secop.a_fecha('fecha_corte') }} as fecha_corte
    from fuente
),

-- The same event arrives again in later, overlapping windows: keep the newest copy.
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
    tipo_fuente,
    descripcion,
    fecha_registro_texto,
    fecha_registro,
    portal_actualizado_en,
    fecha_corte
from numerado
where n = 1
