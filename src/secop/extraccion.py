"""Extraction runs.

- ``correr_diario``: the scheduled run. Reads what changed in the last few days (overlapping
  window) from every dataset, plus the purchase processes of contracts that show changes.
- ``correr_rango``: backfill by business date (for example all of 2026), month by month.
- ``correr_historia``: full change history of given contracts, by contract id.

Python only lands data: bronze (raw pages) and silver (same rows as Parquet with a fixed, all-text
schema). Typing, cleaning, history and checks happen in dbt, so every rule lives in one place.
"""

from __future__ import annotations

import gzip
import json
import logging
import os
import re
import secrets
import time
import uuid
from collections.abc import Callable, Iterable
from dataclasses import asdict, dataclass
from datetime import UTC, date, datetime
from pathlib import Path

import pyarrow as pa

from . import config, fechas
from .almacen import Almacen
from .config import Dataset
from .privacidad import preparar_fila
from .socrata import SocrataClient

log = logging.getLogger(__name__)

LOTE_IDS = 150
_ID_VALIDO = re.compile(r"^[A-Za-z0-9._-]+$")
# Contract states that mean the contract was changed after signing.
ESTADOS_CON_CAMBIOS = {"Modificado", "Prorrogado", "cedido", "Suspendido"}


@dataclass
class Resumen:
    dataset: str
    fecha_corte: str
    origen: str
    filas: int = 0
    paginas: int = 0
    archivos_reemplazados: int = 0
    segundos: float = 0.0
    consultas: int = 0
    id_corrida: str = ""


def filtro_ventana(ds: Dataset, fecha_corte: date, dias: int) -> str:
    if not ds.filtro_ventana:
        raise ValueError(f"{ds.nombre} no se extrae por ventana")
    return ds.filtro_ventana.format(**fechas.ventana(fecha_corte, dias))


def filtro_rango(ds: Dataset, desde: date, hasta: date) -> str:
    if not ds.filtro_rango:
        raise ValueError(f"{ds.nombre} no se extrae por rango de fechas")
    return ds.filtro_rango.format(
        desde=fechas.inicio_dia_local(desde), hasta=fechas.inicio_dia_local(hasta)
    )


def filtros_por_ids(columna: str, ids: Iterable[str], lote: int = LOTE_IDS) -> list[str]:
    """`columna in ('a','b',...)` in batches. Ids with odd characters are skipped (no injection)."""
    validos = sorted({i.strip() for i in ids if i and _ID_VALIDO.match(i.strip())})
    return [
        f"{columna} in (" + ",".join(f"'{i}'" for i in validos[n : n + lote]) + ")"
        for n in range(0, len(validos), lote)
    ]


def esquema(ds: Dataset) -> pa.Schema:
    return pa.schema([(c, pa.string()) for c in ds.columnas_silver])


def tiene_cambios(fila: dict[str, str | None]) -> bool:
    """A contract row that shows changes after signing (extra days or a 'changed' state)."""
    try:
        dias = float(fila.get("dias_adicionados") or 0)
    except ValueError:
        dias = 0.0
    return dias > 0 or (fila.get("estado_contrato") or "") in ESTADOS_CON_CAMBIOS


class Extractor:
    def __init__(
        self,
        almacen: Almacen,
        cliente: SocrataClient,
        sal: str,
        fecha_corte: date,
        id_corrida: str | None = None,
    ) -> None:
        self.almacen = almacen
        self.cliente = cliente
        self.sal = sal
        self.fecha_corte = fecha_corte
        self.id_corrida = id_corrida or uuid.uuid4().hex[:12]

    def extraer(
        self,
        ds: Dataset,
        filtros: list[str],
        origen: str,
        al_leer: Callable[[list[dict[str, str | None]]], None] | None = None,
    ) -> Resumen:
        fc = self.fecha_corte.isoformat()
        bronze = self.almacen.particion("bronze", ds.nombre, fc)
        silver = self.almacen.particion("silver", ds.nombre, fc)
        reemplazados = self.almacen.borrar_origen(bronze, origen)
        reemplazados += self.almacen.borrar_origen(silver, origen)

        inicio = time.monotonic()
        ingestado_en = datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%S")
        select = ",".join(ds.columnas)
        paginas = filas_total = 0
        for filtro in filtros:
            for pagina in self.cliente.paginas(
                ds.id_socrata,
                select=select,
                where=filtro,
                order=ds.orden,
                tam_pagina=ds.tam_pagina,
            ):
                filas = [preparar_fila(ds, f, self.sal) for f in pagina]
                if al_leer:
                    al_leer(filas)
                self._escribir(ds, bronze, silver, origen, paginas, filas, ingestado_en)
                paginas += 1
                filas_total += len(filas)
            log.info("%s: %d filas hasta ahora (%s)", ds.nombre, filas_total, origen)

        if paginas == 0:
            # Write an empty file so the table and its schema exist even on a quiet day.
            self._escribir(ds, None, silver, origen, 0, [], ingestado_en)

        resumen = Resumen(
            dataset=ds.nombre,
            fecha_corte=fc,
            origen=origen,
            filas=filas_total,
            paginas=paginas,
            archivos_reemplazados=reemplazados,
            segundos=round(time.monotonic() - inicio, 1),
            consultas=len(filtros),
            id_corrida=self.id_corrida,
        )
        self.almacen.escribir_json(
            self.almacen.ruta(
                "meta", "corridas", f"fecha_corte={fc}", f"{ds.nombre}-{origen}.json"
            ),
            asdict(resumen),
        )
        return resumen

    def _escribir(
        self,
        ds: Dataset,
        bronze: str | None,
        silver: str,
        origen: str,
        numero: int,
        filas: list[dict[str, str | None]],
        ingestado_en: str,
    ) -> None:
        nombre = f"{origen}-{numero:05d}"
        if bronze is not None:
            lineas = "".join(json.dumps(f, ensure_ascii=False) + "\n" for f in filas)
            self.almacen.escribir_bytes(
                f"{bronze}/{nombre}.json.gz", gzip.compress(lineas.encode("utf-8"), mtime=0)
            )
        meta = {
            "ingestado_en": ingestado_en,
            "id_corrida": self.id_corrida,
            "origen_extraccion": origen,
        }
        columnas = {
            c: [meta[c]] * len(filas) if c in meta else [f.get(c) for f in filas]
            for c in ds.columnas_silver
        }
        self.almacen.escribir_parquet(
            f"{silver}/{nombre}.parquet", pa.table(columnas, schema=esquema(ds))
        )


def _procesos(ext: Extractor, ids: set[str], origen: str) -> Resumen:
    return ext.extraer(config.PROCESOS, filtros_por_ids("id_del_portafolio", ids), origen)


def correr_diario(
    almacen: Almacen,
    cliente: SocrataClient,
    sal: str,
    fecha_corte: date,
    datasets: list[str] | None = None,
    ventana_dias: int = 3,
) -> list[Resumen]:
    ext = Extractor(almacen, cliente, sal, fecha_corte)
    resumenes: list[Resumen] = []
    procesos: set[str] = set()

    def recolectar(filas: list[dict[str, str | None]]) -> None:
        procesos.update(
            f["proceso_de_compra"] for f in filas if f.get("proceso_de_compra") and tiene_cambios(f)
        )

    elegidos = config.obtener(datasets)
    for ds in elegidos:
        if ds.nombre == "procesos":
            continue
        resumenes.append(
            ext.extraer(
                ds,
                [filtro_ventana(ds, fecha_corte, ventana_dias)],
                origen="ventana",
                al_leer=recolectar if ds.nombre == "contratos" else None,
            )
        )
    if any(ds.nombre == "contratos" for ds in elegidos):
        resumenes.append(_procesos(ext, procesos, origen="ventana"))
    return resumenes


def correr_rango(
    almacen: Almacen,
    cliente: SocrataClient,
    sal: str,
    fecha_corte: date,
    desde: date,
    hasta: date,
    datasets: list[str] | None = None,
    por: str = "mes",
) -> list[Resumen]:
    ext = Extractor(almacen, cliente, sal, fecha_corte)
    origen = f"rango-{desde:%Y%m%d}-{hasta:%Y%m%d}"
    tramos = fechas.tramos(desde, hasta, por)
    resumenes: list[Resumen] = []
    procesos: set[str] = set()

    def recolectar(filas: list[dict[str, str | None]]) -> None:
        procesos.update(
            f["proceso_de_compra"] for f in filas if f.get("proceso_de_compra") and tiene_cambios(f)
        )

    elegidos = config.obtener(datasets)
    for ds in elegidos:
        if ds.nombre == "procesos":
            continue
        filtros = [filtro_rango(ds, a, b) for a, b in tramos]
        resumenes.append(
            ext.extraer(ds, filtros, origen, recolectar if ds.nombre == "contratos" else None)
        )
    if any(ds.nombre == "contratos" for ds in elegidos):
        resumenes.append(_procesos(ext, procesos, origen))
    return resumenes


def correr_historia(
    almacen: Almacen,
    cliente: SocrataClient,
    sal: str,
    fecha_corte: date,
    ids_contrato: Iterable[str],
    datasets: tuple[str, ...] = config.DATASETS_EVENTOS,
) -> list[Resumen]:
    ext = Extractor(almacen, cliente, sal, fecha_corte)
    ids = sorted(set(ids_contrato))
    resumenes = []
    for ds in config.obtener(list(datasets)):
        if not ds.columna_contrato:
            continue
        resumenes.append(ext.extraer(ds, filtros_por_ids(ds.columna_contrato, ids), "historia"))
    return resumenes


def ids_con_cambios(almacen: Almacen, fecha_corte: date) -> list[str]:
    """Contracts of a silver partition that show changes: the ones worth a history lookup."""
    carpeta = almacen.particion("silver", "contratos", fecha_corte.isoformat())
    tabla = almacen.leer_parquet(carpeta, ["id_contrato", "dias_adicionados", "estado_contrato"])
    if tabla is None:
        return []
    return sorted(
        {f["id_contrato"] for f in tabla.to_pylist() if f["id_contrato"] and tiene_cambios(f)}
    )


def obtener_sal(destino: str) -> str:
    """Key for the contractor hash: SECOP_SAL, or locally a random key kept in <destino>/.sal."""
    sal = os.environ.get("SECOP_SAL")
    if sal:
        return sal
    if destino.startswith("s3://"):
        raise RuntimeError("Falta SECOP_SAL (en AWS se lee del parámetro de SSM)")
    archivo = Path(destino) / ".sal"
    if archivo.exists():
        return archivo.read_text().strip()
    archivo.parent.mkdir(parents=True, exist_ok=True)
    sal = secrets.token_hex(32)
    archivo.write_text(sal)
    archivo.chmod(0o600)
    log.warning("Se creó una sal local nueva en %s", archivo)
    return sal
