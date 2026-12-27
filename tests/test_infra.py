"""Files that must stay in step with the code."""

import json
import subprocess
import sys
from datetime import date
from pathlib import Path

from secop.esquemas import esquemas

RAIZ = Path(__file__).resolve().parents[1]


def test_esquemas_de_glue_coinciden_con_config():
    en_terraform = json.loads((RAIZ / "infra" / "esquemas.json").read_text())
    assert en_terraform == esquemas(), "Regenerar: python -m secop.esquemas > infra/esquemas.json"


def test_entrada_de_backfill_cubre_el_rango_sin_huecos():
    salida = subprocess.run(
        [
            sys.executable,
            str(RAIZ / "scripts" / "backfill_entrada.py"),
            "--desde",
            "2026-01-01",
            "--hasta",
            "2026-03-15",
        ],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    tareas = json.loads(salida)["tareas"]
    for dataset in ("contratos", "adiciones", "modificaciones", "suspensiones"):
        tramos = [(t["desde"], t["hasta"]) for t in tareas if t["dataset"] == dataset]
        assert tramos[0][0] == "2026-01-01" and tramos[-1][1] == "2026-03-15"
        assert all(a[1] == b[0] for a, b in zip(tramos, tramos[1:], strict=False))
    semanas = [t for t in tareas if t["dataset"] == "contratos"]
    assert all(
        (date.fromisoformat(t["hasta"]) - date.fromisoformat(t["desde"])).days <= 7 for t in semanas
    )
