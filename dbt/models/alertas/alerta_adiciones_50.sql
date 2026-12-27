-- Contracts whose additions are above 50 % of the initial value (Ley 80 de 1993, art. 40,
-- parágrafo). It is a flag for a person to review, not a finding:
--   * entities under a special regime ("Contratación régimen especial", for example ESE
--     hospitals) are not bound by this cap, so those rows say so;
--   * the law measures the cap in minimum monthly wages, this table in pesos;
--   * the initial value is exact only when a daily run saw the contract on its signing day.
--     Otherwise it is estimated from the purchase process (awarded value or base price),
--     only when that process has a single contract and a single lot.
with actual as (
    select * from {{ ref('contratos_actual') }}
),

primera as (
    select id_contrato, valor as valor_primera_version, tipo_cambio as tipo_primera_version
    from {{ ref('contrato_versiones') }}
    where version = 1
),

contratos_por_proceso as (
    select proceso_de_compra, count(*) as contratos
    from actual
    where proceso_de_compra is not null
    group by 1
),

procesos as (
    select
        id_del_portafolio,
        count(*) as procesos,
        max(precio_base) as precio_base,
        max(valor_total_adjudicacion) as valor_total_adjudicacion,
        max(numero_de_lotes) as numero_de_lotes
    from {{ ref('stg_procesos') }}
    where id_del_portafolio is not null
    group by 1
),

valor_inicial as (
    select
        a.id_contrato,
        p1.tipo_primera_version = 'firma' as visto_en_firma,
        coalesce(pr.procesos = 1 and cp.contratos = 1 and coalesce(pr.numero_de_lotes, 1) <= 1, false)
            as proceso_de_un_contrato,
        p1.valor_primera_version,
        pr.valor_total_adjudicacion,
        pr.precio_base
    from actual as a
    left join primera as p1
        on p1.id_contrato = a.id_contrato
    left join contratos_por_proceso as cp
        on cp.proceso_de_compra = a.proceso_de_compra
    left join procesos as pr
        on pr.id_del_portafolio = a.proceso_de_compra
),

elegido as (
    select
        id_contrato,
        case
            when visto_en_firma then valor_primera_version
            when proceso_de_un_contrato and valor_total_adjudicacion > 0 then valor_total_adjudicacion
            when proceso_de_un_contrato and precio_base > 0 then precio_base
        end as valor_inicial,
        case
            when visto_en_firma then 'foto del día de la firma'
            when proceso_de_un_contrato and valor_total_adjudicacion > 0
                then 'valor adjudicado del proceso, estimado'
            when proceso_de_un_contrato and precio_base > 0 then 'precio base del proceso, estimado'
        end as fuente_valor_inicial
    from valor_inicial
),

calculo as (
    select
        a.id_contrato,
        a.nombre_entidad,
        a.departamento,
        a.modalidad_de_contratacion,
        a.tipo_de_contrato,
        a.estado_contrato,
        a.es_persona_natural,
        a.url_proceso,
        e.valor_inicial,
        e.fuente_valor_inicial,
        a.valor_del_contrato as valor_actual,
        a.valor_del_contrato - e.valor_inicial as valor_adicionado,
        (a.valor_del_contrato - e.valor_inicial) / e.valor_inicial as proporcion_adicionada,
        coalesce(lower(a.modalidad_de_contratacion) like '%régimen especial%', false)
            as regimen_especial
    from actual as a
    inner join elegido as e
        on e.id_contrato = a.id_contrato
    where e.valor_inicial > 0
        and a.valor_del_contrato is not null
)

select
    *,
    round(100 * proporcion_adicionada, 1) as pct_adicionado,
    -- Where to look first: special regimes may not have the cap, and estimates are less sure.
    case
        when regimen_especial then 'baja'
        when fuente_valor_inicial = 'foto del día de la firma' then 'alta'
        else 'media'
    end as prioridad,
    'Las adiciones suman ' || cast(round(100 * proporcion_adicionada, 1) as varchar)
        || ' % del valor inicial (' || fuente_valor_inicial || '). La Ley 80 de 1993, art. 40, '
        || 'pone un tope de 50 % para las adiciones.'
        || case
            when regimen_especial
                then ' Ojo: la modalidad es de régimen especial, donde ese tope puede no aplicar.'
            else ''
        end as motivo
from calculo
where proporcion_adicionada > {{ var('umbral_adiciones') }}
