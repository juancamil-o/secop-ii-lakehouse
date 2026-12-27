#!/usr/bin/env bash
# Builds the two Lambda packages in build/ for Linux x86_64 and Python 3.12, from any machine:
#   build/extraer.zip  the secop package + requests + pyarrow
#   build/dbt.zip      the secop package (no extras) + dbt-core + dbt-athena + the dbt project
#                      (in proyecto_dbt/: a folder named dbt would clash with the dbt library)
# Needs uv (https://docs.astral.sh/uv/) and, for `dbt deps`, the project's dev environment.
set -euo pipefail

raiz="$(cd "$(dirname "$0")/.." && pwd)"
salida="$raiz/build"
plataforma=(--python-platform x86_64-manylinux2014 --python-version 3.12 --only-binary :all:)

rm -rf "$salida"
mkdir -p "$salida/ruedas" "$salida/extraer" "$salida/dbt"

echo "== rueda del paquete secop"
uv build --wheel --out-dir "$salida/ruedas" "$raiz" >/dev/null
rueda="$(ls "$salida"/ruedas/secop_ii_lakehouse-*.whl)"

echo "== paquete de extracción"
uv pip install --quiet --target "$salida/extraer" "${plataforma[@]}" "$rueda"

echo "== paquete de dbt"
uv pip install --quiet --target "$salida/dbt" "${plataforma[@]}" --no-deps "$rueda"
uv pip install --quiet --target "$salida/dbt" "${plataforma[@]}" "dbt-core>=1.10,<2" "dbt-athena>=1.10"
(cd "$raiz/dbt" && dbt deps --quiet)
rsync -a --exclude target --exclude target_athena --exclude logs --exclude "*.duckdb" "$raiz/dbt/" "$salida/dbt/proyecto_dbt/"

# boto3 and botocore come with the Lambda runtime; leaving them out saves ~80 MB.
rm -rf "$salida"/{extraer,dbt}/{boto3,botocore,s3transfer}{,-*.dist-info}
find "$salida/extraer" "$salida/dbt" -name '__pycache__' -type d -prune -exec rm -rf {} +

for nombre in extraer dbt; do
  (cd "$salida/$nombre" && zip -qr9 "../$nombre.zip" .)
  printf '%-8s %8s comprimido, %8s sin comprimir\n' "$nombre" \
    "$(du -h "$salida/$nombre.zip" | cut -f1)" "$(du -sh "$salida/$nombre" | cut -f1)"
done
echo "Listo. Límite de Lambda: 250 MB sin comprimir."
