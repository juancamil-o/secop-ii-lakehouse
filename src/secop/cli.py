"""Command line: `secop extraer | backfill | historia`.

Examples
    secop extraer                                  # today's run (Colombia date), 3-day window
    secop extraer --fecha-corte 2026-12-24 --destino s3://my-bucket
    secop backfill --desde 2026-01-01 --hasta 2026-12-26
    secop historia --desde-silver 2026-12-26       # full history of contracts that changed
"""

from __future__ import annotations

import argparse
import logging
import os
import sys
from pathlib import Path

from . import extraccion, fechas
from .almacen import Almacen
from .socrata import SocrataClient


def _cliente() -> SocrataClient:
    return SocrataClient(app_token=os.environ.get("SOCRATA_APP_TOKEN") or None)


def _imprimir(resumenes: list[extraccion.Resumen]) -> None:
    print(f"{'dataset':<16}{'origen':<28}{'filas':>10}{'páginas':>9}{'segundos':>10}")
    for r in resumenes:
        print(f"{r.dataset:<16}{r.origen:<28}{r.filas:>10}{r.paginas:>9}{r.segundos:>10}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="secop", description=__doc__.splitlines()[0])
    parser.add_argument(
        "--destino",
        default=os.environ.get("SECOP_DESTINO", "data"),
        help="carpeta local o s3://bucket (por defecto: data)",
    )
    parser.add_argument(
        "--fecha-corte",
        default=None,
        help="fecha de la foto, YYYY-MM-DD (por defecto: hoy en Colombia)",
    )
    parser.add_argument("-v", "--verbose", action="store_true")
    sub = parser.add_subparsers(dest="comando", required=True)

    p = sub.add_parser("extraer", help="corrida diaria por ventana")
    p.add_argument("--ventana-dias", type=int, default=3)
    p.add_argument("--datasets", default=None, help="lista separada por comas")

    p = sub.add_parser("backfill", help="carga histórica por rango de fechas de negocio")
    p.add_argument("--desde", required=True)
    p.add_argument("--hasta", required=True, help="exclusivo")
    p.add_argument("--por", choices=["mes", "dia"], default="mes")
    p.add_argument("--datasets", default=None)

    p = sub.add_parser("historia", help="historia completa de ciertos contratos")
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--ids-archivo", type=Path, help="un id_contrato por línea")
    g.add_argument(
        "--desde-silver",
        metavar="FECHA_CORTE",
        help="contratos con cambios de esa partición de silver",
    )

    args = parser.parse_args(argv)
    logging.basicConfig(
        level=logging.INFO if args.verbose else logging.WARNING,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )
    almacen = Almacen(args.destino)
    sal = extraccion.obtener_sal(args.destino)
    fecha_corte = fechas.leer_fecha(args.fecha_corte)
    datasets = args.datasets.split(",") if getattr(args, "datasets", None) else None

    if args.comando == "extraer":
        resumenes = extraccion.correr_diario(
            almacen, _cliente(), sal, fecha_corte, datasets, args.ventana_dias
        )
    elif args.comando == "backfill":
        resumenes = extraccion.correr_rango(
            almacen,
            _cliente(),
            sal,
            fecha_corte,
            fechas.leer_fecha(args.desde),
            fechas.leer_fecha(args.hasta),
            datasets,
            args.por,
        )
    else:
        if args.ids_archivo:
            ids = [linea.strip() for linea in args.ids_archivo.read_text().splitlines()]
        else:
            ids = extraccion.ids_con_cambios(almacen, fechas.leer_fecha(args.desde_silver))
        print(f"Historia de {len(ids)} contratos")
        resumenes = extraccion.correr_historia(almacen, _cliente(), sal, fecha_corte, ids)

    _imprimir(resumenes)
    return 0


if __name__ == "__main__":
    sys.exit(main())
