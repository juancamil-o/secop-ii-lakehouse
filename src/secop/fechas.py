"""Dates in Colombia time.

Colombia has no daylight saving time, so a fixed UTC-5 offset is exact and avoids depending on
the tz database of the machine (or of the Lambda runtime).
"""

from __future__ import annotations

from datetime import date, datetime, time, timedelta, timezone

ZONA_COLOMBIA = timezone(timedelta(hours=-5), name="America/Bogota")
FORMATO_SOQL = "%Y-%m-%dT%H:%M:%S"


def ahora_colombia() -> datetime:
    return datetime.now(ZONA_COLOMBIA)


def hoy_colombia() -> date:
    return ahora_colombia().date()


def leer_fecha(valor: str | date | None) -> date:
    """'YYYY-MM-DD' -> date. None means today in Colombia."""
    if valor is None or valor == "":
        return hoy_colombia()
    if isinstance(valor, datetime):
        return valor.date()
    if isinstance(valor, date):
        return valor
    return date.fromisoformat(valor)


def inicio_dia_local(dia: date) -> str:
    """Midnight in Colombia as a Socrata floating timestamp (no zone)."""
    return datetime.combine(dia, time.min).strftime(FORMATO_SOQL)


def inicio_dia_utc(dia: date) -> str:
    """Colombia midnight converted to UTC, for Socrata system fields (:updated_at)."""
    local = datetime.combine(dia, time.min, tzinfo=ZONA_COLOMBIA)
    return local.astimezone(timezone.utc).strftime(FORMATO_SOQL)


def ventana(fecha_corte: date, dias: int) -> dict[str, str]:
    """Start of the window that ends at fecha_corte.

    The window overlaps on purpose: each run looks back ``dias`` days, so a row missed by one run
    is caught by the next ones. Repeated rows are harmless because the models drop exact repeats.
    """
    if dias < 1:
        raise ValueError("La ventana debe tener al menos 1 día")
    desde = fecha_corte - timedelta(days=dias)
    return {"desde_local": inicio_dia_local(desde), "desde_utc": inicio_dia_utc(desde)}


def tramos(desde: date, hasta: date, por: str = "mes") -> list[tuple[date, date]]:
    """Split [desde, hasta) into months or days, for backfills that fit in one Lambda run."""
    if hasta <= desde:
        raise ValueError("'hasta' debe ser posterior a 'desde'")
    salida: list[tuple[date, date]] = []
    inicio = desde
    while inicio < hasta:
        if por == "dia":
            fin = inicio + timedelta(days=1)
        elif por == "mes":
            fin = (inicio.replace(day=1) + timedelta(days=32)).replace(day=1)
        else:
            raise ValueError("'por' debe ser 'mes' o 'dia'")
        fin = min(fin, hasta)
        salida.append((inicio, fin))
        inicio = fin
    return salida
