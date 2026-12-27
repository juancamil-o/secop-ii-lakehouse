-- Versions of a contract must be numbered 1, 2, 3... with no gaps, and each version must end
-- exactly when the next one starts. Returns the versions that break the rule.
with versiones as (
    select
        id_contrato,
        version,
        valido_desde,
        valido_hasta,
        es_actual,
        row_number() over (partition by id_contrato order by version) as esperado,
        lead(valido_desde) over (partition by id_contrato order by version) as siguiente_desde,
        count(*) over (partition by id_contrato, version) as repetidas
    from {{ ref('contrato_versiones') }}
)

select *
from versiones
where version <> esperado
    or repetidas > 1
    or (siguiente_desde is null and valido_hasta is not null)
    or (siguiente_desde is not null and (valido_hasta is null or valido_hasta <> siguiente_desde))
    or es_actual <> (valido_hasta is null)
