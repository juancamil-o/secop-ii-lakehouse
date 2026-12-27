import gzip
import json
from datetime import date

import pyarrow.parquet as pq
import pytest

from secop import config, extraccion
from secop.almacen import Almacen

FECHA = date(2026, 12, 26)

CONTRATOS = [
    {
        "id_contrato": "CO1.PCCNTR.1",
        "proceso_de_compra": "CO1.BDOS.1",
        "dias_adicionados": "30",
        "estado_contrato": "Modificado",
        "tipodocproveedor": "Cédula de Ciudadanía",
        "documento_proveedor": "1234567",
        "proveedor_adjudicado": "UNA PERSONA",
    },
    {
        "id_contrato": "CO1.PCCNTR.2",
        "proceso_de_compra": "CO1.BDOS.2",
        "dias_adicionados": "0",
        "estado_contrato": "En ejecución",
        "tipodocproveedor": "NIT",
        "documento_proveedor": "900123456",
        "proveedor_adjudicado": "EMPRESA SAS",
    },
]
ADICIONES = [
    {
        "identificador": "CO1.CTRMOD.1",
        "id_contrato": "CO1.PCCNTR.1",
        "tipo": "Modificacion General",
        "descripcion": "Adición y prórroga",
    }
]


def datos():
    return {
        "jbjy-vk9h": [[CONTRATOS]],
        "cb9c-h8sn": [[ADICIONES]],
        "u8cx-r425": [[]],
        "u99c-7mfm": [[]],
        "p6dx-8zbt": [[[{"id_del_proceso": "CO1.REQ.1", "id_del_portafolio": "CO1.BDOS.1"}]]],
    }


def leer(tmp_path, dataset):
    return pq.read_table(tmp_path / "silver" / dataset / f"fecha_corte={FECHA}").to_pylist()


def test_corrida_diaria_escribe_bronze_silver_y_manifiesto(tmp_path, cliente_falso):
    cliente = cliente_falso(datos())
    resumenes = extraccion.correr_diario(Almacen(str(tmp_path)), cliente, "sal", FECHA)

    assert {r.dataset: r.filas for r in resumenes} == {
        "contratos": 2,
        "adiciones": 1,
        "modificaciones": 0,
        "suspensiones": 0,
        "procesos": 1,
    }
    contratos = leer(tmp_path, "contratos")
    assert list(contratos[0]) == list(config.CONTRATOS.columnas_silver)
    persona = next(c for c in contratos if c["id_contrato"] == "CO1.PCCNTR.1")
    assert persona["proveedor_adjudicado"] == "PERSONA NATURAL"
    assert persona["documento_proveedor"] is None
    assert persona["origen_extraccion"] == "ventana"

    bronze = tmp_path / "bronze" / "contratos" / f"fecha_corte={FECHA}" / "ventana-00000.json.gz"
    lineas = gzip.decompress(bronze.read_bytes()).splitlines()
    filas_bronze = [json.loads(linea) for linea in lineas]
    assert "1234567" not in json.dumps(filas_bronze)

    manifiesto = tmp_path / "meta" / "corridas" / f"fecha_corte={FECHA}" / "contratos-ventana.json"
    assert json.loads(manifiesto.read_text())["filas"] == 2


def test_procesos_solo_de_contratos_con_cambios(tmp_path, cliente_falso):
    cliente = cliente_falso(datos())
    extraccion.correr_diario(Almacen(str(tmp_path)), cliente, "sal", FECHA)
    consulta_procesos = [w for d, w in cliente.consultas if d == "p6dx-8zbt"]
    assert consulta_procesos == ["id_del_portafolio in ('CO1.BDOS.1')"]


def test_ventanas_por_dataset(tmp_path, cliente_falso):
    cliente = cliente_falso(datos())
    extraccion.correr_diario(Almacen(str(tmp_path)), cliente, "sal", FECHA, ventana_dias=3)
    filtros = dict(cliente.consultas)
    assert filtros["jbjy-vk9h"] == (
        "fecha_de_firma >= '2026-12-23T00:00:00' OR ultima_actualizacion >= '2026-12-23T00:00:00'"
    )
    assert filtros["cb9c-h8sn"] == ":updated_at >= '2026-12-23T05:00:00'"


def test_repetir_la_corrida_reemplaza_sus_archivos(tmp_path, cliente_falso):
    almacen = Almacen(str(tmp_path))
    extraccion.correr_diario(almacen, cliente_falso(datos()), "sal", FECHA)
    resumenes = extraccion.correr_diario(almacen, cliente_falso(datos()), "sal", FECHA)

    assert len(leer(tmp_path, "contratos")) == 2
    assert next(r for r in resumenes if r.dataset == "contratos").archivos_reemplazados == 2


def test_dia_sin_datos_deja_tabla_vacia_con_esquema(tmp_path, cliente_falso):
    extraccion.correr_diario(
        Almacen(str(tmp_path)), cliente_falso(datos()), "sal", FECHA, datasets=["modificaciones"]
    )
    tabla = pq.read_table(tmp_path / "silver" / "modificaciones" / f"fecha_corte={FECHA}")
    assert tabla.num_rows == 0
    assert tabla.schema.names == list(config.MODIFICACIONES.columnas_silver)


def test_filtros_por_ids_en_lotes_y_sin_inyeccion():
    ids = [f"CO1.PCCNTR.{n}" for n in range(320)] + ["x' or '1'='1", "", None]
    filtros = extraccion.filtros_por_ids("id_contrato", ids)
    assert len(filtros) == 3
    assert "or '1'" not in " ".join(filtros)
    assert filtros[0].startswith("id_contrato in ('CO1.PCCNTR.0','CO1.PCCNTR.1',")


@pytest.mark.parametrize(
    ("fila", "esperado"),
    [
        ({"dias_adicionados": "0", "estado_contrato": "En ejecución"}, False),
        ({"dias_adicionados": "15", "estado_contrato": "En ejecución"}, True),
        ({"dias_adicionados": None, "estado_contrato": "Suspendido"}, True),
        ({"dias_adicionados": "no es número", "estado_contrato": None}, False),
    ],
)
def test_tiene_cambios(fila, esperado):
    assert extraccion.tiene_cambios(fila) is esperado


def test_rango_por_fecha_de_negocio(tmp_path, cliente_falso):
    cliente = cliente_falso(datos())
    extraccion.correr_rango(
        Almacen(str(tmp_path)),
        cliente,
        "sal",
        FECHA,
        date(2026, 1, 1),
        date(2026, 3, 1),
        datasets=["adiciones"],
    )
    assert [w for _, w in cliente.consultas] == [
        "fecharegistro >= '2026-01-01T00:00:00' AND fecharegistro < '2026-02-01T00:00:00'",
        "fecharegistro >= '2026-02-01T00:00:00' AND fecharegistro < '2026-03-01T00:00:00'",
    ]
