import json
import os
import time
from datetime import timedelta

import requests

from queries import hoy_colombia, queryFechaDeFirmaDia, queryFechaDeFirmaMesPasado

BASE_URL = "https://www.datos.gov.co/resource/jbjy-vk9h.json"
TAM_PAGINA = 50_000          # máximo que Socrata entrega por página
REINTENTOS = 5

json_path = os.getenv("JSON_PATH", "datosDeHoy.json")


def make_request(params):
    """Una página. Reintenta si Socrata responde 429/5xx y falla con error claro si no."""
    for intento in range(REINTENTOS):
        response = requests.get(BASE_URL, params=params, timeout=(10, 300))
        if response.status_code in (429, 500, 502, 503, 504) and intento < REINTENTOS - 1:
            time.sleep(2 ** intento)
            continue
        response.raise_for_status()
        return response.json()


def traer_todo(params):
    """Pagina con $limit/$offset hasta que una página llega incompleta."""
    filas, offset = [], 0
    while True:
        pagina = make_request({**params, "$limit": TAM_PAGINA, "$offset": offset})
        filas.extend(pagina)
        if len(pagina) < TAM_PAGINA:
            return filas
        offset += TAM_PAGINA


def calcular_fecha_retro(dias_retro: int = 1) -> str:
    """
    Devuelve la fecha en formato YYYY-MM-DD restando `dias_retro` desde hoy (hora de Colombia).
    """
    return (hoy_colombia() - timedelta(days=dias_retro)).strftime("%Y-%m-%d")


def extraerContratosDelDia(dia):
    dia = calcular_fecha_retro(dia)
    data = traer_todo(queryFechaDeFirmaDia(dia))
    print(f'Número de contratos en la fecha {dia}: {len(data)}')

    # Guardar como NDJSON (uno por línea)
    with open(json_path, "w", encoding="utf-8") as f:
        for record in data:
            f.write(json.dumps(record, ensure_ascii=False) + "\n")
    return len(data)


def extraerContratosDelMes():
    data = traer_todo(queryFechaDeFirmaMesPasado())
    print(f'Número de contratos firmados el mes pasado: {len(data)}')
    with open("datosDelMesPasado.json", "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=4)
    return len(data)


def extraerContratoIndividual(NIT):
    return traer_todo({"documento_proveedor": NIT, "$order": "id_contrato"})
