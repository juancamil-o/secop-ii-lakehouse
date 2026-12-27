{{ config(materialized='table') }}

-- The latest snapshot of each contract, with its descriptive fields.
with numerado as (
    select
        *,
        row_number() over (
            partition by id_contrato
            order by ultima_actualizacion desc nulls last, fecha_corte desc, ingestado_en desc
        ) as n
    from {{ ref('stg_contratos') }}
    where id_contrato is not null
)

select
    id_contrato,
    proceso_de_compra,
    referencia_del_contrato,
    estado_contrato,
    nombre_entidad,
    nit_entidad,
    departamento,
    ciudad,
    orden,
    sector,
    rama,
    tipo_de_contrato,
    modalidad_de_contratacion,
    objeto_del_contrato,
    tipo_documento_proveedor,
    es_persona_natural,
    proveedor_hash,
    proveedor_adjudicado,
    documento_proveedor,
    valor_del_contrato,
    valor_pagado,
    dias_adicionados,
    fecha_de_firma,
    fecha_de_inicio,
    fecha_de_fin,
    ultima_actualizacion,
    url_proceso,
    fecha_corte as visto_por_ultima_vez
from numerado
where n = 1
