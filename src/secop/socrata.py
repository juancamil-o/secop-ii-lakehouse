"""Small client for the Socrata (SODA 2.x) API of datos.gov.co.

What it guarantees:
- every row of a query is read, page by page, with a stable ``$order``;
- 429 and 5xx answers are retried with backoff (and ``Retry-After`` when Socrata sends it);
- any other error stops the run with the message from Socrata, instead of returning 0 rows.
"""

from __future__ import annotations

import contextlib
import logging
import time
from collections.abc import Callable, Iterator
from typing import Any

import requests

from .config import DOMINIO_SOCRATA

log = logging.getLogger(__name__)

ESTADOS_REINTENTABLES = {429, 500, 502, 503, 504}


class SocrataError(RuntimeError):
    """The query failed and retrying will not help (or retries ran out)."""


class SocrataClient:
    def __init__(
        self,
        dominio: str = DOMINIO_SOCRATA,
        app_token: str | None = None,
        tam_pagina: int = 50_000,
        timeout: tuple[float, float] = (10.0, 300.0),
        max_intentos: int = 6,
        espera_base: float = 2.0,
        session: requests.Session | None = None,
        dormir: Callable[[float], None] = time.sleep,
    ) -> None:
        if tam_pagina < 1:
            raise ValueError("tam_pagina debe ser positivo")
        self.dominio = dominio
        self.tam_pagina = tam_pagina
        self.timeout = timeout
        self.max_intentos = max_intentos
        self.espera_base = espera_base
        self.session = session or requests.Session()
        self.dormir = dormir
        if app_token:
            # An app token raises Socrata's rate limits. Optional.
            self.session.headers["X-App-Token"] = app_token

    def url(self, dataset_id: str) -> str:
        return f"https://{self.dominio}/resource/{dataset_id}.json"

    def paginas(
        self,
        dataset_id: str,
        *,
        select: str,
        where: str | None,
        order: str,
        tam_pagina: int | None = None,
    ) -> Iterator[list[dict[str, Any]]]:
        """Yield every page of the query. Stops after the first short page."""
        limite = tam_pagina or self.tam_pagina
        offset = 0
        while True:
            params: dict[str, Any] = {
                "$select": select,
                "$order": order,
                "$limit": limite,
                "$offset": offset,
            }
            if where:
                params["$where"] = where
            filas = self._get(dataset_id, params)
            if filas:
                yield filas
            if len(filas) < limite:
                return
            offset += limite

    def _get(self, dataset_id: str, params: dict[str, Any]) -> list[dict[str, Any]]:
        url = self.url(dataset_id)
        for intento in range(1, self.max_intentos + 1):
            try:
                resp = self.session.get(url, params=params, timeout=self.timeout)
            except (requests.ConnectionError, requests.Timeout) as exc:
                if intento == self.max_intentos:
                    raise SocrataError(
                        f"{dataset_id}: sin respuesta tras {intento} intentos"
                    ) from exc
                self._esperar(intento, None, f"{type(exc).__name__}")
                continue

            if resp.status_code == 200:
                datos = resp.json()
                if not isinstance(datos, list):
                    raise SocrataError(f"{dataset_id}: respuesta inesperada: {str(datos)[:200]}")
                return datos

            if resp.status_code in ESTADOS_REINTENTABLES and intento < self.max_intentos:
                self._esperar(intento, resp.headers.get("Retry-After"), f"HTTP {resp.status_code}")
                continue

            raise SocrataError(
                f"{dataset_id}: HTTP {resp.status_code} con offset {params.get('$offset')}: "
                f"{resp.text[:300]}"
            )
        raise SocrataError(f"{dataset_id}: se agotaron los intentos")  # pragma: no cover

    def _esperar(self, intento: int, retry_after: str | None, motivo: str) -> None:
        espera = self.espera_base * 2 ** (intento - 1)
        if retry_after:
            with contextlib.suppress(ValueError):
                espera = max(espera, float(retry_after))
        espera = min(espera, 120.0)
        log.warning("Socrata %s; reintento %d en %.0f s", motivo, intento, espera)
        self.dormir(espera)
