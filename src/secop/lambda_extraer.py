"""AWS Lambda: one extraction task of the Step Functions workflow.

Event examples
    {"dataset": "contratos"}                                    daily window (procesos ride along)
    {"dataset": "adiciones", "fecha_corte": "2026-12-26"}       daily window for a given date
    {"dataset": "contratos", "desde": "2026-01-05", "hasta": "2026-01-12"}   backfill range

Environment: SECOP_DESTINO (s3://bucket), SECOP_SAL_PARAM and SOCRATA_TOKEN_PARAM (SSM names),
SECOP_VENTANA_DIAS (default 3).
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

SAL_SIN_CONFIGURAR = "sin-configurar"


@cache
def _parametro(nombre: str) -> str:
    import boto3  # provided by the Lambda runtime

    respuesta = boto3.client("ssm").get_parameter(Name=nombre, WithDecryption=True)
    return respuesta["Parameter"]["Value"]


def _sal() -> str:
    nombre = os.environ.get("SECOP_SAL_PARAM")
    sal = _parametro(nombre) if nombre else os.environ.get("SECOP_SAL", "")
    if not sal or sal == SAL_SIN_CONFIGURAR:
        raise RuntimeError(
            "La sal del hash no está configurada. Ver README: aws ssm put-parameter ... --overwrite"
        )
    return sal


def _token() -> str | None:
    nombre = os.environ.get("SOCRATA_TOKEN_PARAM")
    valor = _parametro(nombre) if nombre else os.environ.get("SOCRATA_APP_TOKEN", "")
    return valor if valor and valor != "sin-token" else None


def handler(event: dict[str, Any] | None, context: Any = None) -> dict[str, Any]:
    event = event or {}
    fecha_corte = fechas.leer_fecha(event.get("fecha_corte"))
    datasets = [event["dataset"]] if event.get("dataset") else None
    almacen = Almacen(os.environ["SECOP_DESTINO"])
    cliente = SocrataClient(app_token=_token())

    if event.get("desde") and event.get("hasta"):
        resumenes = extraccion.correr_rango(
            almacen,
            cliente,
            _sal(),
            fecha_corte,
            fechas.leer_fecha(event["desde"]),
            fechas.leer_fecha(event["hasta"]),
            datasets,
            por=event.get("por", "mes"),
        )
    else:
        dias = int(event.get("ventana_dias") or os.environ.get("SECOP_VENTANA_DIAS", "3"))
        resumenes = extraccion.correr_diario(almacen, cliente, _sal(), fecha_corte, datasets, dias)

    salida = {"fecha_corte": fecha_corte.isoformat(), "resumenes": [asdict(r) for r in resumenes]}
    log.info(json.dumps(salida))
    return salida
