-- Each contract with history has exactly one current version, and every contract seen by the
-- daily runs has a history.
with actuales as (
    select id_contrato, count(*) as versiones_actuales
    from {{ ref('contrato_versiones') }}
    where es_actual
    group by 1
)

select c.id_contrato, coalesce(a.versiones_actuales, 0) as versiones_actuales
from {{ ref('contratos_actual') }} as c
left join actuales as a
    on a.id_contrato = c.id_contrato
where coalesce(a.versiones_actuales, 0) <> 1
