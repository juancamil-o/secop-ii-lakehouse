-- Every known state of every contract, from two sources:
--   foto_diaria  : what a daily run saw (complete state, Colombia time)
--   modificacion : value, end date and extra days right after a published modification.
--                  This is how the history before the first daily run is rebuilt.
with fotos as (
    select
        id_contrato,
        observado_en as valido_desde,
        'foto_diaria' as fuente_estado,
        cast(null as varchar) as id_evento_estado,
        valor,
        fecha_fin,
        dias_adicionados,
        estado,
        estado_grupo,
        estado_grupo_anterior,
        proveedor_hash,
        cambio_estado,
        cambio_proveedor,
        fecha_de_firma,
        2 as orden_fuente,
        cast(fecha_corte as varchar) as desempate
    from {{ ref('int_contrato_fotos') }}
),

modificaciones as (
    select
        id_contrato,
        fecha_aprobacion as valido_desde,
        'modificacion' as fuente_estado,
        id_evento as id_evento_estado,
        valor_despues as valor,
        cast(fecha_fin_despues as date) as fecha_fin,
        dias_adicionados_despues as dias_adicionados,
        cast(null as varchar) as estado,
        cast(null as varchar) as estado_grupo,
        cast(null as varchar) as estado_grupo_anterior,
        cast(null as varchar) as proveedor_hash,
        false as cambio_estado,
        false as cambio_proveedor,
        cast(null as timestamp) as fecha_de_firma,
        1 as orden_fuente,
        id_evento as desempate
    from {{ ref('stg_modificaciones') }}
    where es_efectiva
        and fecha_aprobacion is not null
        and id_contrato is not null
)

select * from fotos
union all
select * from modificaciones
