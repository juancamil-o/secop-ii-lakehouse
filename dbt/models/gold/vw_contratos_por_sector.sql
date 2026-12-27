-- Contracts signed on the reference day by sector. Empty sectors show as SIN_SECTOR
-- (set in stg_contratos) so missing data is visible instead of silently dropped.
select
    sector,
    count(*) as num_contratos,
    sum(valor_del_contrato) as total_contratado,
    round(sum(valor_del_contrato) / 1e6, 2) as total_millones
from {{ ref('contratos_actual') }}
where cast(fecha_de_firma as date) = {{ secop.fecha_referencia() }}
group by sector
order by total_contratado desc
