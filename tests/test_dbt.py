"""dbt build on DuckDB over the real (masked) sample in tests/fixtures/silver.

Runs every model, data test and unit test, then checks the history of one real contract:
CO1.PCCNTR.8861746, a service contract of a public hospital network in Bogotá, extended
five times. Its contractor is a natural person and only shows as "PERSONA NATURAL".
"""

import os
import shutil
import subprocess
from pathlib import Path

import pytest

duckdb = pytest.importorskip("duckdb")
pytest.importorskip("dbt")

RAIZ = Path(__file__).resolve().parents[1]
PROYECTO = RAIZ / "dbt"
DBT = shutil.which("dbt") or str(Path(os.sys.executable).parent / "dbt")

pytestmark = pytest.mark.dbt


@pytest.fixture(scope="module")
def base(tmp_path_factory):
    tmp = tmp_path_factory.mktemp("dbt")
    entorno = {
        **os.environ,
        "SECOP_DATA_DIR": str(RAIZ / "tests" / "fixtures"),
        "SECOP_DUCKDB_PATH": str(tmp / "secop.duckdb"),
        "DBT_PROFILES_DIR": str(PROYECTO),
    }
    comunes = [
        "--project-dir",
        str(PROYECTO),
        "--target-path",
        str(tmp / "target"),
        "--log-path",
        str(tmp / "logs"),
    ]
    if not (PROYECTO / "dbt_packages").exists():
        subprocess.run([DBT, "deps", *comunes], check=True, env=entorno)
    resultado = subprocess.run(
        [DBT, "build", *comunes, "--vars", "{fecha_referencia: '2026-12-24'}"],
        env=entorno,
        capture_output=True,
        text=True,
    )
    assert resultado.returncode == 0, resultado.stdout[-4000:]
    return duckdb.connect(str(tmp / "secop.duckdb"), read_only=True)


def test_historial_de_un_contrato_real(base):
    versiones = base.sql(
        """select version, tipo_cambio, valor, cast(fecha_fin as varchar), es_actual
           from secop_gold.contrato_versiones where id_contrato = 'CO1.PCCNTR.8861746'
           order by version"""
    ).fetchall()
    assert [v[2] for v in versiones] == [16842940, 19405085, 21992704, 27127188, 29095407, 30293453]
    assert [v[3] for v in versiones][-1] == "2027-01-07"
    assert all(v[1] == "adicion+prorroga" for v in versiones)
    assert [v[4] for v in versiones] == [False] * 5 + [True]


def test_el_ultimo_cambio_solo_esta_en_adiciones_y_se_une_a_la_foto(base):
    fila = base.execute(
        """select fuente, valor_antes, valor_despues, tipo_cambio
           from secop_gold.historial_cambios
           where id_contrato = 'CO1.PCCNTR.8861746' order by fecha_cambio desc limit 1"""
    ).fetchone()
    assert fila == ("adiciones", 29095407, 30293453, "adicion+prorroga")


def test_alerta_de_adiciones_con_nota_de_regimen_especial(base):
    fila = base.execute(
        """select pct_adicionado, regimen_especial, prioridad
           from secop_gold.alerta_adiciones_50 where id_contrato = 'CO1.PCCNTR.8861746'"""
    ).fetchone()
    assert fila == (112.0, True, "baja")


def test_vistas_del_articulo_mantienen_nombres_y_columnas(base):
    columnas = {
        "vw_contratos_por_departamento_cod": [
            "codigo_departamento",
            "departamento_norm",
            "num_contratos",
            "total_contratado",
            "total_millones",
        ],
        "vw_contratos_por_sector": [
            "sector",
            "num_contratos",
            "total_contratado",
            "total_millones",
        ],
        "vw_modalidad_contratacion": [
            "modalidad_de_contratacion",
            "num_contratos",
            "total_contratado",
        ],
        "vw_top10_entidades": ["nombre_entidad", "total_contratado"],
    }
    for vista, esperadas in columnas.items():
        consulta = base.sql(f"select * from secop_gold.{vista}")
        assert [d[0] for d in consulta.description] == esperadas


def test_ninguna_persona_natural_tiene_nombre_o_documento(base):
    assert base.execute(
        """select count(*) from secop_gold.contratos_actual
           where es_persona_natural
             and (documento_proveedor is not null or proveedor_adjudicado <> 'PERSONA NATURAL')"""
    ).fetchone() == (0,)
