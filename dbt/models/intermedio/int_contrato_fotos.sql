-- Distinct states of each contract as observed by the daily runs ("fotos").
-- The state is what matters for change tracking: value, end date, extra days, state and
-- contractor. Payment fields change often and do not make a new version.
with fotos as (
    select
        id_contrato,
        -- When the state was set: the last update in SECOP, else the signing (never updated).
        coalesce(ultima_actualizacion, fecha_de_firma, cast(fecha_corte as timestamp)) as observado_en,
        fecha_corte,
        ingestado_en,
        valor_del_contrato as valor,
        cast(fecha_de_fin as date) as fecha_fin,
        dias_adicionados,
        estado_contrato as estado,
        {{ secop.grupo_estado('estado_contrato') }} as estado_grupo,
        proveedor_hash,
        fecha_de_firma
    from {{ ref('stg_contratos') }}
    where id_contrato is not null
),

-- Overlapping windows bring the same observation several times: keep its first arrival.
unicas as (
    select
        *,
        row_number() over (
            partition by
                id_contrato, observado_en, valor, fecha_fin, dias_adicionados, estado, proveedor_hash
            order by fecha_corte, ingestado_en
        ) as n
    from fotos
)

select
    id_contrato,
    observado_en,
    fecha_corte,
    valor,
    fecha_fin,
    dias_adicionados,
    estado,
    estado_grupo,
    proveedor_hash,
    fecha_de_firma
from unicas
where n = 1
