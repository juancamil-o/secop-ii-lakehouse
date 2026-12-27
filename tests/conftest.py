from __future__ import annotations

from collections.abc import Iterator
from typing import Any

import pytest


class RespuestaFalsa:
    def __init__(
        self, status: int, datos: Any = None, headers: dict | None = None, texto: str = ""
    ) -> None:
        self.status_code = status
        self._datos = datos
        self.headers = headers or {}
        self.text = texto

    def json(self) -> Any:
        return self._datos


class SesionFalsa:
    """Stands in for requests.Session: returns the given answers in order."""

    def __init__(self, respuestas: list[Any]) -> None:
        self.respuestas = list(respuestas)
        self.llamadas: list[tuple[str, dict]] = []
        self.headers: dict[str, str] = {}

    def get(self, url: str, params: dict | None = None, timeout: Any = None) -> RespuestaFalsa:
        self.llamadas.append((url, dict(params or {})))
        respuesta = self.respuestas.pop(0)
        if isinstance(respuesta, Exception):
            raise respuesta
        return respuesta


class ClienteFalso:
    """Stands in for SocrataClient: each call for a dataset returns its next list of pages."""

    def __init__(self, datos: dict[str, list[list[list[dict]]]]) -> None:
        self.datos = {k: list(v) for k, v in datos.items()}
        self.consultas: list[tuple[str, str | None]] = []

    def paginas(
        self, dataset_id: str, *, select: str, where: str | None, order: str, tam_pagina=None
    ) -> Iterator[list[dict]]:
        self.consultas.append((dataset_id, where))
        pendientes = self.datos.get(dataset_id) or []
        yield from (pendientes.pop(0) if pendientes else [])


@pytest.fixture
def sesion_falsa():
    return SesionFalsa


@pytest.fixture
def respuesta():
    return RespuestaFalsa


@pytest.fixture
def cliente_falso():
    return ClienteFalso
