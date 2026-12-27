-- Changes per day and type, for the dashboard. A change with two types (adición + prórroga)
-- counts once in its combined label.
select
    cast(fecha_cambio as date) as dia,
    tipo_cambio,
    count(*) as num_cambios,
    count(distinct id_contrato) as num_contratos,
    sum(case when delta_valor > 0 then delta_valor end) as valor_adicionado
from {{ ref('historial_cambios') }}
where tipo_cambio <> 'firma'
group by 1, 2
