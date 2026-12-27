"""Silver table columns, for the Glue tables in Terraform.

    python -m secop.esquemas > infra/esquemas.json

A test checks that infra/esquemas.json matches config.py, so the two cannot drift apart.
"""

from __future__ import annotations

import json

from . import config


def esquemas() -> dict[str, list[str]]:
    return {nombre: list(ds.columnas_silver) for nombre, ds in config.DATASETS.items()}


def main() -> None:
    print(json.dumps(esquemas(), indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
