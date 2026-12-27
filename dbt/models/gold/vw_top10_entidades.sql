-- The ten entities that signed the most value on the reference day.
select
    nombre_entidad,
    sum(valor_del_contrato) as total_contratado
from {{ ref('contratos_actual') }}
where cast(fecha_de_firma as date) = {{ secop.fecha_referencia() }}
group by nombre_entidad
order by total_contratado desc
limit 10
