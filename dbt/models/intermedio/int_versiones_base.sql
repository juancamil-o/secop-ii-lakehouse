-- The version timeline of each contract, before looking at the source events.
-- Consecutive states that change nothing that matters collapse into one version. Each version
-- knows the one before it, so the change can be read from the values themselves (dif_*).
{%- set orden = "partition by id_contrato order by valido_desde, orden_fuente, desempate" %}
{%- set acumulado = orden ~ " rows between unbounded preceding and current row" %}

with estados as (
    select
        *,
        -- Running counts of known values: rows after an unknown value share a group with the
        -- last known one, so a missing value means "unchanged" instead of hiding a change.
        count(valor) over ({{ acumulado }}) as grupo_valor,
        count(fecha_fin) over ({{ acumulado }}) as grupo_fecha_fin,
        count(dias_adicionados) over ({{ acumulado }}) as grupo_dias,
        count(proveedor_hash) over ({{ acumulado }}) as grupo_proveedor,
        count(estado) over ({{ acumulado }}) as grupo_estado
    from {{ ref('int_contrato_estados') }}
),

rellenos as (
    select
        id_contrato,
        valido_desde,
        orden_fuente,
        desempate,
        fuente_estado,
        id_evento_estado,
        max(valor) over (partition by id_contrato, grupo_valor) as valor,
        max(fecha_fin) over (partition by id_contrato, grupo_fecha_fin) as fecha_fin,
        max(dias_adicionados) over (partition by id_contrato, grupo_dias) as dias_adicionados,
        max(proveedor_hash) over (partition by id_contrato, grupo_proveedor) as proveedor_hash,
        -- Modifications do not say the state: they keep the one of the last snapshot. Before
        -- the first snapshot, a contract that is being modified is taken as active.
        max(estado) over (partition by id_contrato, grupo_estado) as estado,
        coalesce(max(estado_grupo) over (partition by id_contrato, grupo_estado), 'activo')
            as estado_grupo,
        fecha_de_firma
    from estados
),

comparados as (
    select
        *,
        row_number() over ({{ orden }}) as fila,
        lag(valor) over ({{ orden }}) as valor_fila_anterior,
        lag(fecha_fin) over ({{ orden }}) as fecha_fin_fila_anterior,
        lag(dias_adicionados) over ({{ orden }}) as dias_fila_anterior,
        lag(estado_grupo) over ({{ orden }}) as estado_grupo_fila_anterior,
        lag(proveedor_hash) over ({{ orden }}) as proveedor_fila_anterior
    from rellenos
),

con_cambios as (
    select
        *,
        coalesce(estado_grupo <> estado_grupo_fila_anterior, false) as cambio_estado,
        coalesce(proveedor_hash <> proveedor_fila_anterior, false) as cambio_proveedor
    from comparados
),

-- A row starts a new version when a known value differs from the last known one.
nuevas as (
    select *
    from con_cambios
    where fila = 1
        or abs(valor - valor_fila_anterior) >= 1
        or fecha_fin <> fecha_fin_fila_anterior
        or dias_adicionados <> dias_fila_anterior
        or cambio_estado
        or cambio_proveedor
),

versiones as (
    select
        id_contrato,
        row_number() over ({{ orden }}) as version,
        valido_desde,
        lead(valido_desde) over ({{ orden }}) as valido_hasta,
        fuente_estado,
        id_evento_estado,
        valor,
        lag(valor) over ({{ orden }}) as valor_anterior,
        fecha_fin,
        lag(fecha_fin) over ({{ orden }}) as fecha_fin_anterior,
        dias_adicionados,
        lag(dias_adicionados) over ({{ orden }}) as dias_anterior,
        estado,
        estado_grupo,
        lag(estado_grupo) over ({{ orden }}) as estado_grupo_anterior,
        proveedor_hash,
        cambio_estado,
        cambio_proveedor,
        fecha_de_firma
    from nuevas
),

banderas as (
    select
        *,
        coalesce(valor - valor_anterior >= 1, false) as dif_adicion,
        coalesce(valor_anterior - valor >= 1, false) as dif_reduccion,
        coalesce(fecha_fin > fecha_fin_anterior, false)
            or coalesce(dias_adicionados > dias_anterior, false) as dif_prorroga,
        coalesce(fecha_fin < fecha_fin_anterior, false)
            and estado_grupo <> 'terminado' as dif_reduccion_plazo,
        cambio_estado and estado_grupo = 'suspendido' as dif_suspension,
        cambio_estado and estado_grupo_anterior = 'suspendido' and estado_grupo = 'activo'
            as dif_reanudacion,
        cambio_proveedor or (cambio_estado and estado_grupo = 'cedido') as dif_cesion,
        cambio_estado and estado_grupo = 'terminado'
            and {{ secop.termina_antes('valido_desde', 'fecha_fin_anterior') }}
            as dif_terminacion_anticipada,
        cambio_estado and estado_grupo = 'terminado'
            and not {{ secop.termina_antes('valido_desde', 'fecha_fin_anterior') }}
            as dif_terminacion
    from versiones
)

select
    *,
    nullif(concat_ws('; ',
        case when dif_adicion then 'el valor subió de '
            || {{ secop.numero_texto('valor_anterior') }} || ' a ' || {{ secop.numero_texto('valor') }} end,
        case when dif_reduccion then 'el valor bajó de '
            || {{ secop.numero_texto('valor_anterior') }} || ' a ' || {{ secop.numero_texto('valor') }} end,
        case when coalesce(fecha_fin > fecha_fin_anterior, false) then 'la fecha de fin pasó de '
            || cast(fecha_fin_anterior as varchar) || ' a ' || cast(fecha_fin as varchar) end,
        case when coalesce(fecha_fin < fecha_fin_anterior, false) then 'la fecha de fin se adelantó de '
            || cast(fecha_fin_anterior as varchar) || ' a ' || cast(fecha_fin as varchar) end,
        case when coalesce(dias_adicionados > dias_anterior, false)
                and not coalesce(fecha_fin > fecha_fin_anterior, false)
            then 'los días adicionados pasaron de ' || {{ secop.numero_texto('dias_anterior') }}
                || ' a ' || {{ secop.numero_texto('dias_adicionados') }} end,
        case when cambio_estado then 'el estado pasó a ' || coalesce(estado, estado_grupo) end,
        case when dif_terminacion_anticipada then 'terminó antes de la fecha de fin ('
            || cast(fecha_fin_anterior as varchar) || ')' end,
        case when cambio_proveedor then 'cambió el contratista (huella del documento distinta)' end
    ), '') as regla_valores
from banderas
