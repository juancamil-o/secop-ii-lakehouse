import pytest

from secop import config
from secop.privacidad import (
    a_texto,
    es_persona_natural,
    huella,
    ocultar_documentos,
    preparar_fila,
)


@pytest.mark.parametrize(
    ("tipo", "esperado"),
    [
        ("NIT", False),
        (" nit ", False),
        ("Cédula de Ciudadanía", True),
        ("Otro", True),
        (None, True),
    ],
)
def test_todo_lo_que_no_es_nit_es_persona(tipo, esperado):
    assert es_persona_natural(tipo) is esperado


def test_huella_estable_con_clave_y_sin_formato():
    assert huella("1.234.567", "sal") == huella("1234567", "sal")
    assert huella("1234567", "sal") != huella("1234567", "otra-sal")
    assert len(huella("1234567", "sal")) == 24
    assert huella(None, "sal") is None
    assert huella(" - ", "sal") is None


def test_persona_natural_queda_oculta():
    fila = {
        "id_contrato": "CO1.PCCNTR.1",
        "tipodocproveedor": "Cédula de Ciudadanía",
        "documento_proveedor": "1234567",
        "proveedor_adjudicado": "NOMBRE DE UNA PERSONA",
        "nombre_del_banco": "BANCO",
    }
    salida = preparar_fila(config.CONTRATOS, fila, "sal")
    assert salida["proveedor_adjudicado"] == "PERSONA NATURAL"
    assert salida["documento_proveedor"] is None
    assert salida["es_persona_natural"] == "true"
    assert salida["proveedor_hash"] == huella("1234567", "sal")
    assert "nombre_del_banco" not in salida


def test_empresa_conserva_nombre_y_nit():
    fila = {
        "tipodocproveedor": "NIT",
        "documento_proveedor": "900123456",
        "proveedor_adjudicado": "EMPRESA SAS",
    }
    salida = preparar_fila(config.CONTRATOS, fila, "sal")
    assert salida["proveedor_adjudicado"] == "EMPRESA SAS"
    assert salida["documento_proveedor"] == "900123456"
    assert salida["es_persona_natural"] == "false"


def test_solo_columnas_permitidas_y_campos_de_sistema_renombrados():
    fila = {"identificador": "CO1.CTRMOD.1", ":updated_at": "2026-12-24T10:00:00.000Z", "x": "y"}
    salida = preparar_fila(config.ADICIONES, fila, "sal")
    assert set(salida) == {
        c for c in config.ADICIONES.columnas_silver if c not in config.COLUMNAS_META
    }
    assert salida["portal_actualizado_en"] == "2026-12-24T10:00:00.000Z"
    assert "x" not in salida


def test_documentos_en_texto_libre_se_ocultan_al_extraer():
    fila = {"descripcion": "Cesión a contratista identificado con C.C. 1.234.567.890"}
    salida = preparar_fila(config.ADICIONES, fila, "sal")
    assert salida["descripcion"] == "Cesión a contratista identificado con C.C. [documento]"


@pytest.mark.parametrize(
    ("texto", "esperado"),
    [
        ("cédula de ciudadanía No. 1234567", "cédula de ciudadanía No. [documento]"),
        ("celular 3001234567", "celular [número]"),
        ("CC1032456789", "CC[documento]"),
        ("por valor de $14.290.000 pesos", "por valor de $14.290.000 pesos"),
        ("contrato CO1.PCCNTR.8861746 adición", "contrato CO1.PCCNTR.8861746 adición"),
        ("documento No. 2 del contrato", "documento No. 2 del contrato"),
        ("PS 2026 118 ADI NO. 1", "PS 2026 118 ADI NO. 1"),
        (None, None),
    ],
)
def test_ocultar_documentos(texto, esperado):
    assert ocultar_documentos(texto) == esperado


def test_a_texto_un_solo_tipo():
    assert a_texto({"url": "https://x"}) == "https://x"
    assert a_texto(True) == "true"
    assert a_texto(12) == "12"
    assert a_texto(["b", "a"]) == '["b", "a"]'
    assert a_texto(None) is None
