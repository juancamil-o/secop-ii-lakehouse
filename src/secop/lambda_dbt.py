"""AWS Lambda: runs the dbt project against Athena after the extraction.

Event: {"comando": "build"} (also "run", "test", "seed"). Unit tests are skipped here; they
run in CI against DuckDB. This module imports nothing heavy, so the dbt package does not
need pyarrow.
"""

from __future__ import annotations

import json
import os
from typing import Any

COMANDOS = {"build", "run", "test", "seed"}


def handler(event: dict[str, Any] | None, context: Any = None) -> dict[str, Any]:
    from dbt.cli.main import dbtRunner  # only packaged in the dbt function

    event = event or {}
    proyecto = os.environ.get("DBT_PROJECT_DIR", "/var/task/proyecto_dbt")
    comando = event.get("comando", "build")
    if comando not in COMANDOS:
        raise ValueError(f"Comando dbt no permitido: {comando}")
    args = [
        comando,
        "--project-dir",
        proyecto,
        "--profiles-dir",
        proyecto,
        "--target",
        "athena",
        "--target-path",
        "/tmp/dbt/target",
        "--log-path",
        "/tmp/dbt/logs",
    ]
    if comando in {"build", "test"}:
        args += ["--exclude-resource-type", "unit_test"]

    resultado = dbtRunner().invoke(args)
    resultados = getattr(resultado.result, "results", None) or []
    fallas = [
        {"nodo": r.node.unique_id, "estado": str(r.status), "mensaje": r.message}
        for r in resultados
        if str(r.status) in {"error", "fail"}
    ]
    if not resultado.success:
        detalle = json.dumps(fallas, ensure_ascii=False)[:3000] or str(resultado.exception)
        raise RuntimeError(f"dbt {comando} falló: {detalle}")
    advertencias = [r.node.unique_id for r in resultados if str(r.status) == "warn"]
    return {"ok": True, "comando": comando, "advertencias": advertencias}
