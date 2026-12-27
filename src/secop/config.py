"""Which public datasets the pipeline reads and which columns it keeps.

All datasets live on datos.gov.co (Socrata). The column lists are allowlists: the pipeline asks
Socrata only for these columns with ``$select``, so fields the project does not need (bank
accounts, IDs of supervisors and legal representatives...) never reach the lake.
"""

from __future__ import annotations

from dataclasses import dataclass

DOMINIO_SOCRATA = "www.datos.gov.co"

# Socrata system field -> column name in the lake.
CAMPOS_SISTEMA = {":updated_at": "portal_actualizado_en"}

# Metadata added to every silver row.
COLUMNAS_META = ("ingestado_en", "id_corrida", "origen_extraccion")


@dataclass(frozen=True)
class Dataset:
    nombre: str
    id_socrata: str
    titulo: str
    columnas: tuple[str, ...]
    orden: str
    # Daily run: rows that changed since the start of the window.
    # {desde_local} is Colombia time; {desde_utc} is UTC (Socrata system fields use UTC).
    filtro_ventana: str | None
    # Backfill by business date: {desde} inclusive, {hasta} exclusive.
    filtro_rango: str | None
    # Column used to fetch the full history of given contracts.
    columna_contrato: str | None = "id_contrato"
    # Columns derived by the pipeline (see privacidad.py).
    derivadas: tuple[str, ...] = ()
    # Free-text columns: ID numbers written inside them are masked (see privacidad.py).
    texto_libre: tuple[str, ...] = ()
    # Rows per request. Contract rows are large (about 4 KB of JSON each), so their pages are
    # smaller: a 10,000-row page is about 40 MB and fits a small Lambda.
    tam_pagina: int = 50_000

    @property
    def columnas_silver(self) -> tuple[str, ...]:
        fuente = tuple(CAMPOS_SISTEMA.get(c, c) for c in self.columnas)
        return fuente + self.derivadas + COLUMNAS_META


CONTRATOS = Dataset(
    nombre="contratos",
    id_socrata="jbjy-vk9h",
    titulo="SECOP II - Contratos Electrónicos",
    columnas=(
        "id_contrato",
        "proceso_de_compra",
        "referencia_del_contrato",
        "estado_contrato",
        "nombre_entidad",
        "nit_entidad",
        "codigo_entidad",
        "departamento",
        "ciudad",
        "localizaci_n",
        "orden",
        "sector",
        "rama",
        "entidad_centralizada",
        "codigo_de_categoria_principal",
        "descripcion_del_proceso",
        "objeto_del_contrato",
        "tipo_de_contrato",
        "modalidad_de_contratacion",
        "justificacion_modalidad_de",
        "fecha_de_firma",
        "fecha_de_inicio_del_contrato",
        "fecha_de_fin_del_contrato",
        "duraci_n_del_contrato",
        "dias_adicionados",
        "el_contrato_puede_ser_prorrogado",
        "fecha_de_notificaci_n_de_prorrogaci_n",
        "ultima_actualizacion",
        "liquidaci_n",
        "fecha_inicio_liquidacion",
        "fecha_fin_liquidacion",
        "tipodocproveedor",
        "documento_proveedor",
        "proveedor_adjudicado",
        "es_grupo",
        "es_pyme",
        "valor_del_contrato",
        "valor_de_pago_adelantado",
        "valor_facturado",
        "valor_pendiente_de_pago",
        "valor_pagado",
        "valor_amortizado",
        "valor_pendiente_de",
        "valor_pendiente_de_ejecucion",
        "saldo_cdp",
        "saldo_vigencia",
        "habilita_pago_adelantado",
        "origen_de_los_recursos",
        "destino_gasto",
        "presupuesto_general_de_la_nacion_pgn",
        "sistema_general_de_participaciones",
        "sistema_general_de_regal_as",
        "recursos_propios_alcald_as_gobernaciones_y_resguardos_ind_genas_",
        "recursos_de_credito",
        "recursos_propios",
        "espostconflicto",
        "urlproceso",
    ),
    # The contracts dataset is reloaded in full every day, so its system fields are useless
    # for increments. ultima_actualizacion and fecha_de_firma are business dates in Colombia time.
    orden="id_contrato",
    filtro_ventana="fecha_de_firma >= '{desde_local}' OR ultima_actualizacion >= '{desde_local}'",
    filtro_rango="fecha_de_firma >= '{desde}' AND fecha_de_firma < '{hasta}'",
    derivadas=("proveedor_hash", "es_persona_natural"),
    texto_libre=("descripcion_del_proceso", "objeto_del_contrato", "justificacion_modalidad_de"),
    tam_pagina=10_000,
)

ADICIONES = Dataset(
    nombre="adiciones",
    id_socrata="cb9c-h8sn",
    titulo="SECOP II - Adiciones",
    columnas=(
        "identificador",
        "id_contrato",
        "tipo",
        "descripcion",
        "fecharegistro",
        ":updated_at",
    ),
    orden=":id",
    # Append-only dataset: :updated_at says when a row reached the portal.
    filtro_ventana=":updated_at >= '{desde_utc}'",
    filtro_rango="fecharegistro >= '{desde}' AND fecharegistro < '{hasta}'",
    texto_libre=("descripcion",),
)

MODIFICACIONES = Dataset(
    nombre="modificaciones",
    id_socrata="u8cx-r425",
    titulo="SECOP II - Modificaciones a contratos",
    columnas=(
        "identificador_modificacion",
        "id_contrato",
        "estado_modificacion",
        "fecha_creacion",
        "fecha_de_aprobacion",
        "fecha_de_carga",
        "valor_modificacion",
        "dias_extendidos",
        "fecha_inicio_contrato",
        "fecha_fin_contrato",
        "proposito_modificacion",
        "descripcion",
        "numero_version",
        "version_anterior_del_contrato",
        ":updated_at",
    ),
    orden=":id",
    # This dataset arrives one or two months late. Filtering by :updated_at (portal arrival
    # time) instead of the approval date is what lets late rows in.
    filtro_ventana=":updated_at >= '{desde_utc}'",
    filtro_rango="fecha_de_aprobacion >= '{desde}' AND fecha_de_aprobacion < '{hasta}'",
    texto_libre=("proposito_modificacion", "descripcion"),
)

SUSPENSIONES = Dataset(
    nombre="suspensiones",
    id_socrata="u99c-7mfm",
    titulo="SECOP II - Suspensiones de Contratos",
    columnas=(
        "id_contrato",
        "tipo",
        "fecha_de_creacion",
        "fecha_de_aprobacion",
        "proposito_de_la_modificacion",
        "fecha_de_inicio_del_contrato",
        "fecha_de_fin_del_contrato",
        ":updated_at",
    ),
    orden=":id",
    filtro_ventana=":updated_at >= '{desde_utc}'",
    filtro_rango="fecha_de_creacion >= '{desde}' AND fecha_de_creacion < '{hasta}'",
    texto_libre=("proposito_de_la_modificacion",),
)

# Only used for the 50 % additions check: the process gives the base price when the pipeline
# did not see the contract on the day it was signed. Fetched by id for the contracts of a run.
PROCESOS = Dataset(
    nombre="procesos",
    id_socrata="p6dx-8zbt",
    titulo="SECOP II - Procesos de Contratación",
    columnas=(
        "id_del_proceso",
        "id_del_portafolio",
        "id_contrato",
        "precio_base",
        "valor_total_adjudicacion",
        "modalidad_de_contratacion",
        "fecha_de_publicacion_del",
        "adjudicado",
        "estado_del_procedimiento",
        "numero_de_lotes",
    ),
    orden=":id",
    filtro_ventana=None,
    filtro_rango=None,
    columna_contrato=None,
)

DATASETS: dict[str, Dataset] = {
    d.nombre: d for d in (CONTRATOS, ADICIONES, MODIFICACIONES, SUSPENSIONES, PROCESOS)
}

# Datasets the daily run reads by window (procesos rides along with contratos).
DATASETS_DIARIOS = ("contratos", "adiciones", "modificaciones", "suspensiones")

# Datasets that hold change events of a contract.
DATASETS_EVENTOS = ("adiciones", "modificaciones", "suspensiones")

# Fields of the contracts dataset left out on purpose, and why. Documented in the README.
EXCLUIDAS_CONTRATOS = {
    "nombre_del_banco": "datos bancarios del contratista",
    "tipo_de_cuenta": "datos bancarios del contratista",
    "n_mero_de_cuenta": "datos bancarios del contratista",
    "nombre_representante_legal": "persona natural",
    "identificaci_n_representante_legal": "documento de una persona",
    "tipo_de_identificaci_n_representante_legal": "documento de una persona",
    "nacionalidad_representante_legal": "persona natural",
    "domicilio_representante_legal": "dirección de una persona",
    "g_nero_representante_legal": "dato personal",
    "nombre_ordenador_del_gasto": "funcionario (persona natural)",
    "tipo_de_documento_ordenador_del_gasto": "documento de una persona",
    "n_mero_de_documento_ordenador_del_gasto": "documento de una persona",
    "nombre_supervisor": "funcionario (persona natural)",
    "tipo_de_documento_supervisor": "documento de una persona",
    "n_mero_de_documento_supervisor": "documento de una persona",
    "nombre_ordenador_de_pago": "funcionario (persona natural)",
    "tipo_de_documento_ordenador_de_pago": "documento de una persona",
    "n_mero_de_documento_ordenador_de_pago": "documento de una persona",
    "codigo_proveedor": "identifica al contratista en la plataforma",
    "direcci_n_de_ejecuci_n_del_contrato": "puede ser la dirección de una persona",
}


def obtener(nombres: list[str] | tuple[str, ...] | None) -> list[Dataset]:
    """Datasets by name, in the order the pipeline must run them (contratos first)."""
    if not nombres:
        nombres = DATASETS_DIARIOS
    desconocidos = [n for n in nombres if n not in DATASETS]
    if desconocidos:
        raise ValueError(f"Datasets desconocidos: {desconocidos}. Opciones: {list(DATASETS)}")
    orden = list(DATASETS)
    return [DATASETS[n] for n in sorted(set(nombres), key=orden.index)]
