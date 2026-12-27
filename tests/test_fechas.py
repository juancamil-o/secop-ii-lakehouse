from datetime import date

import pytest

from secop import fechas


def test_ventana_en_hora_local_y_utc():
    v = fechas.ventana(date(2026, 12, 26), 3)
    assert v == {"desde_local": "2026-12-23T00:00:00", "desde_utc": "2026-12-23T05:00:00"}


def test_ventana_minima():
    with pytest.raises(ValueError):
        fechas.ventana(date(2026, 12, 26), 0)


def test_tramos_por_mes_cubren_el_rango_sin_huecos():
    tramos = fechas.tramos(date(2026, 1, 15), date(2026, 3, 10), "mes")
    assert tramos == [
        (date(2026, 1, 15), date(2026, 2, 1)),
        (date(2026, 2, 1), date(2026, 3, 1)),
        (date(2026, 3, 1), date(2026, 3, 10)),
    ]


def test_tramos_por_dia():
    assert len(fechas.tramos(date(2026, 12, 1), date(2026, 12, 8), "dia")) == 7


@pytest.mark.parametrize("por", ["semana", ""])
def test_tramos_rechaza_unidad_desconocida(por):
    with pytest.raises(ValueError):
        fechas.tramos(date(2026, 1, 1), date(2026, 2, 1), por)


def test_leer_fecha():
    assert fechas.leer_fecha("2026-12-24") == date(2026, 12, 24)
    assert fechas.leer_fecha(None) == fechas.hoy_colombia()
