"""Checks against the real datos.gov.co API. Not run by default or in CI:

    pytest -m red

Each dataset is asked for one row with the project's column list, so a renamed or removed
column (Socrata answers 400 "No such column") shows up here before it breaks a daily run.
"""

import pytest

from secop import config
from secop.socrata import SocrataClient

pytestmark = pytest.mark.red


@pytest.mark.parametrize("ds", list(config.DATASETS.values()), ids=lambda d: d.nombre)
def test_columnas_siguen_existiendo(ds):
    cliente = SocrataClient(tam_pagina=1, max_intentos=3)
    fila = next(
        cliente.paginas(ds.id_socrata, select=",".join(ds.columnas), where=None, order=ds.orden)
    )[0]
    assert set(fila) <= set(ds.columnas)
