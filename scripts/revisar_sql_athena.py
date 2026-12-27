"""Checks the SQL that dbt compiles for Athena, without an AWS account.

    cd dbt && dbt compile --target athena --target-path target_athena
    python scripts/revisar_sql_athena.py dbt/target_athena

Every compiled model and test must parse as Trino SQL (Athena engine v3) and must not use
syntax that only DuckDB understands. The local run and CI use DuckDB, so this is what keeps
the two engines from drifting apart.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

import sqlglot
from sqlglot.errors import ParseError

SOLO_DUCKDB = {
    r"::\s*[a-z]": "cast with '::' (use cast(x as type))",
    r"\bregexp_matches\s*\(": "regexp_matches (use regexp_like)",
    r"\bregexp_full_match\s*\(": "regexp_full_match",
    r"\bstrftime\s*\(": "strftime (use date_format)",
    r"\bstrptime\s*\(": "strptime (use date_parse)",
    r"\bepoch_ms\s*\(": "epoch_ms",
    r"\blist_[a-z_]+\s*\(": "DuckDB list functions",
    r"\bstring_split\s*\(": "string_split (use split)",
    r"\bilike\b": "ILIKE (use lower(x) like ...)",
    r"\bqualify\b": "QUALIFY (not in Athena)",
    r"\bread_parquet\s*\(": "read_parquet (DuckDB file source)",
}


def revisar(carpeta: Path) -> list[str]:
    problemas = []
    archivos = sorted((carpeta / "compiled").rglob("*.sql"))
    if not archivos:
        return [f"no compiled SQL under {carpeta}/compiled (run dbt compile first)"]
    for archivo in archivos:
        sql = archivo.read_text()
        nombre = archivo.relative_to(carpeta)
        sin_comentarios = re.sub(r"--[^\n]*", "", sql)
        sin_textos = re.sub(r"'(?:[^']|'')*'", "''", sin_comentarios)
        for patron, motivo in SOLO_DUCKDB.items():
            if re.search(patron, sin_textos, re.IGNORECASE):
                problemas.append(f"{nombre}: {motivo}")
        try:
            sqlglot.parse(sql, read="trino")
        except ParseError as exc:
            problemas.append(f"{nombre}: not valid Trino SQL: {str(exc).splitlines()[0]}")
    print(f"{len(archivos)} compiled files checked, {len(problemas)} problems")
    return problemas


def main() -> None:
    carpeta = Path(sys.argv[1] if len(sys.argv) > 1 else "dbt/target_athena")
    problemas = revisar(carpeta)
    for p in problemas:
        print("  -", p)
    sys.exit(1 if problemas else 0)


if __name__ == "__main__":
    main()
