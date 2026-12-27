"""AWS Lambda entry points, called by the Step Functions workflow.

extraer_handler  event {"dataset": "contratos", "fecha_corte": "2026-12-26" | null,
                        "desde": ..., "hasta": ...}       (desde/hasta only for backfills)
dbt_handler      event {"comando": "build"}               runs the dbt project against Athena
"""

from __future__ import annotations

import json
import logging
import os
from dataclasses import asdict
from functools import cache
from typing import Any

from . import extraccion, fechas
from .almacen import Almacen
from .socrata import SocrataClient

logging.getLogger().setLevel(logging.INFO)
log = logging.getLogger(__name__)


@cache
def _parametro(nombre: str) -> str:
    import boto3

    respuesta = boto3.client("ssm").get_parameter(Name=nombre, WithDecryption=True)
    return respuesta["Parameter"]["Value"]


def _sal() -> str:
    nombre = os.environ.get("SECOP_SAL_PARAM")
    return _parametro(nombre) if nombre else os.environ["SECOP_SAL"]


def _token() -> str | None:
    nombre = os.environ.get("SOCRATA_TOKEN_PARAM")
    valor = _parametro(nombre) if nombre else os.environ.get("SOCRATA_APP_TOKEN", "")
    return valor if valor and valor != "sin-token" else None


def extraer_handler(event: dict[str, Any] | None, context: Any = None) -> dict[str, Any]:
    event = event or {}
    fecha_corte = fechas.leer_fecha(event.get("fecha_corte"))
    datasets = [event["dataset"]] if event.get("dataset") else None
    almacen = Almacen(os.environ["SECOP_DESTINO"])
    cliente = SocrataClient(app_token=_token())

    if event.get("desde") and event.get("hasta"):
        resumenes = extraccion.correr_rango(
            almacen, cliente, _sal(), fecha_corte,
            fechas.leer_fecha(event["desde"]), fechas.leer_fecha(event["hasta"]), datasets,
        )
    else:
        dias = int(event.get("ventana_dias") or os.environ.get("SECOP_VENTANA_DIAS", "3"))
        resumenes = extraccion.correr_diario(almacen, cliente, _sal(), fecha_corte, datasets, dias)

    salida = {"fecha_corte": fecha_corte.isoformat(), "resumenes": [asdict(r) for r in resumenes]}
    log.info(json.dumps(salida))
    return salida


def dbt_handler(event: dict[str, Any] | None, context: Any = None) -> dict[str, Any]:
    from dbt.cli.main import dbtRunner  # only packaged in the dbt function

    event = event or {}
    proyecto = os.environ.get("DBT_PROJECT_DIR", "/var/task/dbt")
    comando = event.get("comando", "build")
    if comando not in {"build", "run", "test", "seed"}:
        raise ValueError(f"Comando dbt no permitido: {comando}")
    args = [
        comando,
        "--project-dir", proyecto,
        "--profiles-dir", proyecto,
        "--target", "athena",
        "--target-path", "/tmp/dbt/target",
        "--log-path", "/tmp/dbt/logs",
    ]
    if comando == "build":
        args += ["--exclude-resource-type", "unit_test"]

    resultado = dbtRunner().invoke(args)
    fallas = []
    if resultado.result is not None and hasattr(resultado.result, "results"):
        fallas = [
            {"nodo": r.node.unique_id, "estado": str(r.status), "mensaje": r.message}
            for r in resultado.result.results
            if str(r.status) in {"error", "fail"}
        ]
    if not resultado.success:
        raise RuntimeError(f"dbt {comando} falló: {json.dumps(fallas, ensure_ascii=False)[:3000]}")
    advertencias = [
        r.node.unique_id
        for r in getattr(resultado.result, "results", [])
        if str(r.status) == "warn"
    ]
    return {"ok": True, "comando": comando, "advertencias": advertencias}
