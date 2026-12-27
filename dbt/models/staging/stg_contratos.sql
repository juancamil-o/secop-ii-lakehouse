-- Contracts as seen by each run: one row per contract and run (windows overlap on purpose).
-- Text becomes types here, with TRY_CAST: a bad value turns into NULL and dq_registros_marcados
-- says which record and why. Empty sector and modality get explicit labels instead of NULL.
with fuente as (
    select * from {{ source('silver', 'contratos') }}
)

select
    nullif(trim(id_contrato), '') as id_contrato,
    nullif(trim(proceso_de_compra), '') as proceso_de_compra,
    nullif(trim(referencia_del_contrato), '') as referencia_del_contrato,
    nullif(trim(estado_contrato), '') as estado_contrato,
    nullif(trim(nombre_entidad), '') as nombre_entidad,
    nullif(trim(nit_entidad), '') as nit_entidad,
    nullif(trim(codigo_entidad), '') as codigo_entidad,
    nullif(trim(departamento), '') as departamento,
    nullif(trim(ciudad), '') as ciudad,
    nullif(trim(orden), '') as orden,
    coalesce(nullif(trim(sector), ''), 'SIN_SECTOR') as sector,
    nullif(trim(rama), '') as rama,
    nullif(trim(tipo_de_contrato), '') as tipo_de_contrato,
    coalesce(nullif(trim(modalidad_de_contratacion), ''), 'SIN_MODALIDAD') as modalidad_de_contratacion,
    nullif(trim(justificacion_modalidad_de), '') as justificacion_modalidad,
    objeto_del_contrato,
    descripcion_del_proceso,
    nullif(trim(tipodocproveedor), '') as tipo_documento_proveedor,
    es_persona_natural = 'true' as es_persona_natural,
    proveedor_hash,
    proveedor_adjudicado,
    documento_proveedor,
    nullif(trim(es_pyme), '') as es_pyme,
    valor_del_contrato as valor_del_contrato_texto,
    {{ secop.a_numero('valor_del_contrato') }} as valor_del_contrato,
    {{ secop.a_numero('valor_pagado') }} as valor_pagado,
    {{ secop.a_numero('valor_facturado') }} as valor_facturado,
    {{ secop.a_numero('valor_pendiente_de_ejecucion') }} as valor_pendiente_de_ejecucion,
    dias_adicionados as dias_adicionados_texto,
    {{ secop.a_numero('dias_adicionados') }} as dias_adicionados,
    fecha_de_firma as fecha_de_firma_texto,
    {{ secop.a_timestamp('fecha_de_firma') }} as fecha_de_firma,
    {{ secop.a_timestamp('fecha_de_inicio_del_contrato') }} as fecha_de_inicio,
    fecha_de_fin_del_contrato as fecha_de_fin_texto,
    {{ secop.a_timestamp('fecha_de_fin_del_contrato') }} as fecha_de_fin,
    {{ secop.a_timestamp('ultima_actualizacion') }} as ultima_actualizacion,
    nullif(trim(liquidaci_n), '') as liquidacion,
    nullif(trim(origen_de_los_recursos), '') as origen_de_los_recursos,
    nullif(trim(urlproceso), '') as url_proceso,
    {{ secop.a_fecha('fecha_corte') }} as fecha_corte,
    {{ secop.a_timestamp('ingestado_en') }} as ingestado_en,
    origen_extraccion,
    id_corrida
from fuente
