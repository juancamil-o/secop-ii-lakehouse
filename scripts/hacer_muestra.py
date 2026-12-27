"""Builds the small test sample in tests/fixtures/silver from a local run (data/silver).

    python scripts/hacer_muestra.py --duckdb data/secop.duckdb

It picks a few real contracts for each kind of change, copies all their rows (contracts,
events and purchase processes) and makes them safe to publish:
- free text (descriptions, purposes, contract objects) is replaced by the change words it
  mentioned ("ADICIÓN Y PRÓRROGA"), so the text rules are still exercised but no name or
  number written by a person survives;
- contractor hashes are replaced by h0001, h0002... (same contractor, same code);
- natural persons are already "PERSONA NATURAL" with no document (done at extraction);
- a contractor with a NIT whose name does not look like an organization may be a person with a
  business (they have a NIT too), so its name and NIT are dropped from the sample as well.
"""

from __future__ import annotations

import argparse
import re
import shutil
from pathlib import Path

import duckdb
import pyarrow as pa
import pyarrow.parquet as pq

from secop import config
from secop.extraccion import esquema

RAIZ = Path(__file__).resolve().parents[1]
DESTINO = RAIZ / "tests" / "fixtures" / "silver"

# Same words as dbt/macros/reglas.sql (simplified), in the order they are written back.
PALABRAS = [
    (
        "TERMINACIÓN ANTICIPADA",
        r"TERMINACI[OÓ]N ANTICIPADA|TERMIN[A-Z]* ANTICIPADAMENTE|"
        r"TERMIN[A-Z]* (DE |POR )?(COM[UÚ]N|MUTUO) ACUERDO|TERMINACI[OÓ]N (BILATERAL|UNILATERAL)",
    ),
    ("ADICIÓN", r"ADICI[OÓ]N(ES)?\b|ADICIONA[RN]?\b|ADICIONAD[OA]|\bADI NO\b"),
    ("REDUCCIÓN", r"REDUCCI[OÓ]N|REDUCIR|DISMINUCI[OÓ]N|DISMINUIR"),
    (
        "PRÓRROGA",
        r"PR[OÓ]RR?OG|AMPLIA[A-ZÁÉÍÓÚ]* (DEL |EL |DE |EN )?(PLAZO|T[EÉ]RMINO|TIEMPO)|"
        r"\bPRO NO\b",
    ),
    ("CESIÓN", r"CESI[OÓ]N|CESIONARIO|CEDENTE"),
    ("SUSPENSIÓN", r"SUSPENSI[OÓ]N|SUSPEND"),
    ("REANUDACIÓN", r"REANUD|REINICI|REACTIV"),
    (
        "TERMINACIÓN",
        r"TERMINACI[OÓ]N|TERMIN(A|AR|ADO|ADA)\b|FINALIZ|CIERRE|"
        r"(ACTA|INFORME|RECIBO) FINAL",
    ),
    ("LIQUIDACIÓN", r"LIQUIDACI|LIQUID(A|AR|ADO|ADA)\b"),
]
TEXTO_EVENTOS = {
    "adiciones": ["descripcion"],
    "modificaciones": ["proposito_modificacion", "descripcion"],
    "suspensiones": ["proposito_de_la_modificacion"],
}
TEXTO_CONTRATOS = ["descripcion_del_proceso", "objeto_del_contrato"]
ORGANIZACION = re.compile(
    r"\b(S\.?\s?A\.?\s?S|S\.?\s?A|LTDA|E\.?\s?S\.?\s?[EP]|BIC|CONSORCIO|UNI[OÓ]N TEMPORAL"
    r"|FUNDACI[OÓ]N|ASOCIACI[OÓ]N|CORPORACI[OÓ]N|COOPERATIVA|UNIVERSIDAD|CLUB|CAJA|EMPRESA"
    r"|INSTITUTO|HOSPITAL|CL[IÍ]NICA|MUNICIPIO|CONSEJO|RED|SOCIEDAD|COMPA[ÑN][IÍ]A|GRUPO"
    r"|INGENIER[IÍ]A|SERVICIOS|SOLUCIONES|MEDICINA|COLOMBIA)\b",
    re.IGNORECASE,
)
TIPOS = [
    "adicion+prorroga",
    "prorroga",
    "adicion",
    "reduccion",
    "reduccion_plazo",
    "suspension",
    "reanudacion",
    "cesion",
    "terminacion_anticipada",
    "terminacion",
    "liquidacion",
    "terminacion+liquidacion",
    "firma",
    "otro",
]
EJEMPLO = "CO1.PCCNTR.8861746"


def palabras(texto: str | None) -> str | None:
    if texto is None:
        return None
    mayus = texto.upper()
    encontradas = []
    for palabra, patron in PALABRAS:
        if re.search(patron, mayus):
            if palabra == "TERMINACIÓN" and "TERMINACIÓN ANTICIPADA" in encontradas:
                continue
            encontradas.append(palabra)
    return " Y ".join(encontradas) if encontradas else "SIN DESCRIPCIÓN"


def elegir_contratos(con: duckdb.DuckDBPyConnection, por_tipo: int) -> list[str]:
    """A few contracts per kind of change, mostly ones with a contract row ("photo").

    Two contracts that only appear in the event datasets are added too: they happen in real
    runs (an event shows up for a contract that was not in that day's window).
    """
    elegidos = {EJEMPLO}
    for tipo in TIPOS:
        filas = con.execute(
            """
            select id_contrato from secop_gold.historial_cambios
            where tipo_cambio = ?
              and id_contrato in (select id_contrato from secop_gold.contratos_actual)
            group by 1 order by hash(id_contrato) limit ?
            """,
            [tipo, por_tipo],
        ).fetchall()
        elegidos.update(f[0] for f in filas)
    sin_foto = con.execute(
        """
        select id_contrato from secop_gold.historial_cambios
        where id_contrato not in (select id_contrato from secop_gold.contratos_actual)
        group by 1 order by hash(id_contrato) limit 2
        """
    ).fetchall()
    elegidos.update(f[0] for f in sin_foto)
    return sorted(elegidos)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--duckdb", default=str(RAIZ / "data" / "secop.duckdb"))
    parser.add_argument("--silver", default=str(RAIZ / "data" / "silver"))
    parser.add_argument("--por-tipo", type=int, default=3)
    args = parser.parse_args()

    con = duckdb.connect(args.duckdb, read_only=True)
    ids = elegir_contratos(con, args.por_tipo)
    con.execute("create temp table ids as select unnest(?) as id_contrato", [ids])

    def leer(dataset: str) -> pa.Table:
        ruta = f"{args.silver}/{dataset}/*/*.parquet"
        return con.sql(
            f"select * from read_parquet('{ruta}', hive_partitioning = true, "
            "hive_types_autocast = false, union_by_name = true)"
        ).to_arrow_table()

    con.register("contratos_silver", leer("contratos"))
    contratos = con.sql(
        "select * from contratos_silver where id_contrato in (select id_contrato from ids)"
    ).to_arrow_table()
    procesos_ids = {p for p in contratos.column("proceso_de_compra").to_pylist() if p}

    hashes: dict[str, str] = {}

    def codigo(valor: str | None) -> str | None:
        if valor is None:
            return None
        return hashes.setdefault(valor, f"h{len(hashes) + 1:04d}")

    if DESTINO.exists():
        shutil.rmtree(DESTINO)
    totales = {}
    for nombre, ds in config.DATASETS.items():
        if nombre == "contratos":
            tabla = contratos
        else:
            con.register(f"{nombre}_silver", leer(nombre))
            columna = "id_del_portafolio" if nombre == "procesos" else "id_contrato"
            valores = sorted(procesos_ids) if nombre == "procesos" else ids
            tabla = con.sql(
                f"select * from {nombre}_silver where {columna} in (select unnest($valores))",
                params={"valores": valores},
            ).to_arrow_table()
        filas = tabla.to_pylist()
        for fila in filas:
            if nombre == "contratos":
                for c in TEXTO_CONTRATOS:
                    fila[c] = "(texto omitido en la muestra)" if fila.get(c) else None
                fila["proveedor_hash"] = codigo(fila.get("proveedor_hash"))
                if fila.get("es_persona_natural") == "true":
                    fila["documento_proveedor"] = None
                    fila["proveedor_adjudicado"] = "PERSONA NATURAL"
                elif not ORGANIZACION.search(fila.get("proveedor_adjudicado") or ""):
                    fila["documento_proveedor"] = None
                    fila["proveedor_adjudicado"] = "PROVEEDOR CON NIT (nombre omitido)"
            for c in TEXTO_EVENTOS.get(nombre, []):
                fila[c] = palabras(fila.get(c))
        por_fecha: dict[str, list[dict]] = {}
        for fila in filas:
            por_fecha.setdefault(fila.pop("fecha_corte"), []).append(fila)
        for fecha, grupo in sorted(por_fecha.items()):
            carpeta = DESTINO / nombre / f"fecha_corte={fecha}"
            carpeta.mkdir(parents=True, exist_ok=True)
            columnas = {c: [f.get(c) for f in grupo] for c in ds.columnas_silver}
            pq.write_table(pa.table(columnas, schema=esquema(ds)), carpeta / "muestra.parquet")
        totales[nombre] = len(filas)
    print(f"{len(ids)} contratos -> {DESTINO.relative_to(RAIZ)}: {totales}")


if __name__ == "__main__":
    main()
