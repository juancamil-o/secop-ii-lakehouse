{{ config(severity='warn') }}

-- Warns when more than 20 % of the changes of a day could not be given a type ("otro").
-- A warning, not an error: it usually means new wording in the sources that the text rules
-- in macros/reglas.sql do not know yet.
select
    cast(fecha_cambio as date) as dia,
    count(*) as cambios,
    sum(case when tipo_cambio = 'otro' then 1 else 0 end) as sin_clasificar
from {{ ref('historial_cambios') }}
group by 1
having count(*) >= 50
    and sum(case when tipo_cambio = 'otro' then 1 else 0 end) > 0.2 * count(*)
