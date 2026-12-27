-- Privacy: a natural-person contractor must never show a name or a document.
select id_contrato, tipo_documento_proveedor
from {{ ref('contratos_actual') }}
where es_persona_natural
    and (documento_proveedor is not null or proveedor_adjudicado <> 'PERSONA NATURAL')
