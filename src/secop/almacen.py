"""Write files to a local folder or to S3 with the same code (pyarrow.fs).

Layout (Hive-style partitions, read by Athena and DuckDB):
    bronze/<dataset>/fecha_corte=YYYY-MM-DD/<origen>-00000.json.gz   raw pages as received
    silver/<dataset>/fecha_corte=YYYY-MM-DD/<origen>-00000.parquet   same rows, fixed schema
    meta/corridas/fecha_corte=YYYY-MM-DD/<dataset>-<origen>.json     what each run did

Each run first deletes its own files (same dataset, date and origin), so running the same day
twice replaces that day instead of duplicating it.
"""

from __future__ import annotations

import json
import os
import posixpath

import pyarrow as pa
import pyarrow.fs as pafs
import pyarrow.parquet as pq


class Almacen:
    def __init__(self, destino: str) -> None:
        self.destino = destino
        if destino.startswith("s3://"):
            region = os.environ.get("AWS_REGION") or os.environ.get("AWS_DEFAULT_REGION")
            self.fs: pafs.FileSystem = (
                pafs.S3FileSystem(region=region) if region else pafs.S3FileSystem()
            )
            self.base = destino[len("s3://") :].rstrip("/")
            self.es_local = False
        else:
            self.fs = pafs.LocalFileSystem()
            self.base = os.path.abspath(destino)
            self.es_local = True

    def ruta(self, *partes: str) -> str:
        return posixpath.join(self.base, *partes)

    def particion(self, capa: str, dataset: str, fecha_corte: str) -> str:
        return self.ruta(capa, dataset, f"fecha_corte={fecha_corte}")

    def _crear_carpeta(self, ruta_archivo: str) -> None:
        if self.es_local:
            self.fs.create_dir(posixpath.dirname(ruta_archivo), recursive=True)

    def borrar_origen(self, carpeta: str, origen: str) -> int:
        """Delete the files of one origin inside a partition. Returns how many."""
        selector = pafs.FileSelector(carpeta, allow_not_found=True)
        borrados = 0
        for info in self.fs.get_file_info(selector):
            if info.type == pafs.FileType.File and info.base_name.startswith(f"{origen}-"):
                self.fs.delete_file(info.path)
                borrados += 1
        return borrados

    def escribir_bytes(self, ruta: str, datos: bytes) -> None:
        self._crear_carpeta(ruta)
        # compression=None: pyarrow would gzip ".gz" paths again (the bytes are already gzip).
        with self.fs.open_output_stream(ruta, compression=None) as salida:
            salida.write(datos)

    def escribir_json(self, ruta: str, objeto: object) -> None:
        texto = json.dumps(objeto, ensure_ascii=False, indent=2, default=str)
        self.escribir_bytes(ruta, texto.encode("utf-8"))

    def escribir_parquet(self, ruta: str, tabla: pa.Table) -> None:
        self._crear_carpeta(ruta)
        pq.write_table(tabla, ruta, filesystem=self.fs, compression="snappy")

    def leer_parquet(self, carpeta: str, columnas: list[str] | None = None) -> pa.Table | None:
        selector = pafs.FileSelector(carpeta, allow_not_found=True)
        archivos = [
            i.path
            for i in self.fs.get_file_info(selector)
            if i.type == pafs.FileType.File and i.base_name.endswith(".parquet")
        ]
        if not archivos:
            return None
        tablas = [pq.read_table(a, filesystem=self.fs, columns=columnas) for a in sorted(archivos)]
        return pa.concat_tables(tablas)
