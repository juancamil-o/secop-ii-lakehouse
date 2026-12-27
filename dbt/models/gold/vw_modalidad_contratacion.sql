-- Contracts signed on the reference day by procurement method. Empty values show as
-- SIN_MODALIDAD, as the article suggested.
select
    modalidad_de_contratacion,
    count(*) as num_contratos,
    sum(valor_del_contrato) as total_contratado
from {{ ref('contratos_actual') }}
where cast(fecha_de_firma as date) = {{ secop.fecha_referencia() }}
group by modalidad_de_contratacion
order by total_contratado desc
