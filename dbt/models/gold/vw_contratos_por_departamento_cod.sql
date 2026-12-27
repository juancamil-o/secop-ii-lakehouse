-- Same view as in the original article, now built by dbt: contracts signed on the reference day
-- (D-2 in Colombia time) by department, with the DANE code for maps. The department-to-code map
-- moved from an inline MAP to the dim_departamento seed.
with contratos as (
    select
        {{ secop.normalizar_departamento('departamento') }} as departamento_norm,
        valor_del_contrato as valor
    from {{ ref('contratos_actual') }}
    where cast(fecha_de_firma as date) = {{ secop.fecha_referencia() }}
)

select
    coalesce(d.codigo_departamento, 'NA') as codigo_departamento,
    c.departamento_norm,
    count(*) as num_contratos,
    sum(c.valor) as total_contratado,
    round(sum(c.valor) / 1e6, 2) as total_millones
from contratos as c
left join {{ ref('dim_departamento') }} as d
    on d.departamento_norm = c.departamento_norm
group by 1, 2
order by total_contratado desc
