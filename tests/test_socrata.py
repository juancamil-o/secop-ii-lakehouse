import pytest
import requests

from secop.socrata import SocrataClient, SocrataError


def cliente(sesion, **kwargs):
    esperas = []
    c = SocrataClient(session=sesion, dormir=esperas.append, **kwargs)
    return c, esperas


def test_lee_todas_las_paginas_con_offset_y_orden(sesion_falsa, respuesta):
    sesion = sesion_falsa(
        [
            respuesta(200, [{"a": 1}, {"a": 2}]),
            respuesta(200, [{"a": 3}, {"a": 4}]),
            respuesta(200, [{"a": 5}]),
        ]
    )
    c, _ = cliente(sesion, tam_pagina=2)
    paginas = list(c.paginas("jbjy-vk9h", select="a", where="a > 0", order="id_contrato"))

    assert [len(p) for p in paginas] == [2, 2, 1]
    assert [p["$offset"] for _, p in sesion.llamadas] == [0, 2, 4]
    assert all(p["$order"] == "id_contrato" and p["$where"] == "a > 0" for _, p in sesion.llamadas)
    assert sesion.llamadas[0][0] == "https://www.datos.gov.co/resource/jbjy-vk9h.json"


def test_pagina_vacia_al_final_no_se_entrega(sesion_falsa, respuesta):
    sesion = sesion_falsa([respuesta(200, [{"a": 1}, {"a": 2}]), respuesta(200, [])])
    c, _ = cliente(sesion, tam_pagina=2)
    assert list(c.paginas("x", select="a", where=None, order=":id")) == [[{"a": 1}, {"a": 2}]]
    assert "$where" not in sesion.llamadas[0][1]


def test_tam_pagina_por_consulta(sesion_falsa, respuesta):
    sesion = sesion_falsa([respuesta(200, [{"a": 1}])])
    c, _ = cliente(sesion, tam_pagina=50_000)
    list(c.paginas("x", select="a", where=None, order=":id", tam_pagina=10_000))
    assert sesion.llamadas[0][1]["$limit"] == 10_000


def test_reintenta_429_respetando_retry_after(sesion_falsa, respuesta):
    sesion = sesion_falsa(
        [respuesta(429, headers={"Retry-After": "7"}), respuesta(200, [{"a": 1}])]
    )
    c, esperas = cliente(sesion)
    assert list(c.paginas("x", select="a", where=None, order=":id")) == [[{"a": 1}]]
    assert esperas == [7.0]


def test_reintenta_5xx_y_cortes_de_red_con_espera_creciente(sesion_falsa, respuesta):
    sesion = sesion_falsa(
        [respuesta(503), requests.ConnectionError("sin red"), respuesta(200, [{"a": 1}])]
    )
    c, esperas = cliente(sesion, espera_base=2.0)
    assert list(c.paginas("x", select="a", where=None, order=":id")) == [[{"a": 1}]]
    assert esperas == [2.0, 4.0]


def test_error_de_consulta_se_detiene_con_el_mensaje_de_socrata(sesion_falsa, respuesta):
    sesion = sesion_falsa([respuesta(400, texto='{"message": "No such column: foo"}')])
    c, esperas = cliente(sesion)
    with pytest.raises(SocrataError, match="No such column: foo"):
        list(c.paginas("x", select="foo", where=None, order=":id"))
    assert esperas == []


def test_se_agotan_los_intentos(sesion_falsa):
    sesion = sesion_falsa([requests.Timeout("lento")] * 3)
    c, _ = cliente(sesion, max_intentos=3)
    with pytest.raises(SocrataError, match="sin respuesta tras 3 intentos"):
        list(c.paginas("x", select="a", where=None, order=":id"))


def test_app_token_va_en_el_encabezado(sesion_falsa):
    sesion = sesion_falsa([])
    cliente(sesion, app_token="token-de-prueba")
    assert sesion.headers["X-App-Token"] == "token-de-prueba"
