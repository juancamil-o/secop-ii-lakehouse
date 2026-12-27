"""Prints the Step Functions input for a backfill: one task per dataset and date range.

    python scripts/backfill_entrada.py --desde 2026-01-01 > backfill.json
    aws stepfunctions start-execution --state-machine-arn <arn> --input file://backfill.json

Contracts go by week (a busy week is about 200,000 rows, well under the 15-minute Lambda limit;
use --dias-contratos 3 if a task in January runs out of time); event datasets go by month.
`hasta` is exclusive and defaults to today.
"""

from __future__ import annotations

import argparse
import json
from datetime import date, timedelta

POR_SEMANA = ("contratos",)
POR_MES = ("adiciones", "modificaciones", "suspensiones")


def semanas(desde: date, hasta: date, dias: int = 7) -> list[tuple[date, date]]:
    tramos, inicio = [], desde
    while inicio < hasta:
        fin = min(inicio + timedelta(days=dias), hasta)
        tramos.append((inicio, fin))
        inicio = fin
    return tramos


def meses(desde: date, hasta: date) -> list[tuple[date, date]]:
    tramos, inicio = [], desde
    while inicio < hasta:
        siguiente = date(inicio.year + inicio.month // 12, inicio.month % 12 + 1, 1)
        fin = min(siguiente, hasta)
        tramos.append((inicio, fin))
        inicio = fin
    return tramos


def tareas(desde: date, hasta: date, dias_contratos: int = 7) -> list[dict[str, str]]:
    salida = []
    for dataset in POR_SEMANA:
        salida += [
            {"dataset": dataset, "desde": a.isoformat(), "hasta": b.isoformat(), "por": "dia"}
            for a, b in semanas(desde, hasta, dias_contratos)
        ]
    for dataset in POR_MES:
        salida += [
            {"dataset": dataset, "desde": a.isoformat(), "hasta": b.isoformat()}
            for a, b in meses(desde, hasta)
        ]
    return salida


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--desde", type=date.fromisoformat, required=True)
    parser.add_argument("--hasta", type=date.fromisoformat, default=date.today())
    parser.add_argument("--dias-contratos", type=int, default=7, help="days per contracts task")
    args = parser.parse_args()
    tramos = tareas(args.desde, args.hasta, args.dias_contratos)
    print(json.dumps({"tareas": tramos}, indent=2))


if __name__ == "__main__":
    main()
