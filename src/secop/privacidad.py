"""Keep personal data out of the lake.

Rules, applied before anything is written (bronze included):
1. Only allowlisted columns are kept (see config.py). Bank accounts and the IDs of supervisors or
   legal representatives are never requested.
2. When the contractor is a natural person (any document type other than NIT), the name becomes
   "PERSONA NATURAL" and the document is dropped. The pipeline keeps only a keyed hash of the
   document (HMAC-SHA256), which is enough to notice that the contractor changed (a transfer,
   "cesión") without storing who it is. The key ("sal") lives in AWS SSM, not in the code.
3. In free-text fields (descriptions, purposes), numbers that look like an ID document are
   replaced: after words like "C.C.", "cédula" or "identificado", and any long bare number
   (7 to 12 digits, also phone numbers). Names inside free text cannot be found reliably and
   stay as SECOP publishes them; the dashboards do not show free text.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import re
from typing import Any

from .config import CAMPOS_SISTEMA, Dataset

TIPOS_DOCUMENTO_EMPRESA = {"NIT"}
NOMBRE_PERSONA_NATURAL = "PERSONA NATURAL"
_NO_ALFANUMERICO = re.compile(r"[^0-9A-Z]")

# A whole word ("C.C.", "cédula", "identificado"...), not letters inside another word.
_MARCA_DOCUMENTO = (
    r"\b(?:C\.?\s?C\.?|C[EÉ]DULA|IDENTIFICAD[OA]S?|DOCUMENTO|C\.?\s?E\.?|PASAPORTE"
    r"|N\.?I\.?T\.?)(?![A-Za-zÁÉÍÓÚáéíóúÑñ])"
)
# 4 to 12 digits, with or without dots or commas between them: 1.234.567 or 1234567.
_NUMERO_DOCUMENTO = r"\d(?:[.,]?\d){3,11}(?:\s?-\s?\d)?(?!\d)"
_DOCUMENTO_CON_MARCA = re.compile(
    rf"({_MARCA_DOCUMENTO}[^0-9]{{0,25}}?){_NUMERO_DOCUMENTO}", re.IGNORECASE
)
_NUMERO_LARGO = re.compile(r"(?<![\w.])\d{7,12}(?!\w)")


def es_persona_natural(tipo_documento: str | None) -> bool:
    """Everything that is not a NIT is treated as a person (also 'Otro' and 'No Definido')."""
    return (tipo_documento or "").strip().upper() not in TIPOS_DOCUMENTO_EMPRESA


def normalizar_documento(documento: str) -> str:
    return _NO_ALFANUMERICO.sub("", documento.upper())


def huella(documento: str | None, sal: str) -> str | None:
    """Keyed hash of a document. Same document + same key -> same value."""
    if not documento:
        return None
    limpio = normalizar_documento(str(documento))
    if not limpio:
        return None
    return hmac.new(sal.encode(), limpio.encode(), hashlib.sha256).hexdigest()[:24]


def ocultar_documentos(texto: str | None) -> str | None:
    """Mask ID numbers inside free text. Amounts like $14.290.000 are kept."""
    if not texto:
        return texto
    texto = _DOCUMENTO_CON_MARCA.sub(lambda m: m.group(1) + "[documento]", texto)
    return _NUMERO_LARGO.sub("[número]", texto)


def a_texto(valor: Any) -> str | None:
    """Socrata sends almost everything as text; urls come as {"url": ...}. Keep one type."""
    if valor is None:
        return None
    if isinstance(valor, str):
        return valor
    if isinstance(valor, bool):
        return "true" if valor else "false"
    if isinstance(valor, dict) and "url" in valor:
        return str(valor["url"])
    if isinstance(valor, dict | list):
        return json.dumps(valor, ensure_ascii=False, sort_keys=True)
    return str(valor)


def preparar_fila(dataset: Dataset, fila: dict[str, Any], sal: str) -> dict[str, str | None]:
    """Allowlist + text values + protection of natural persons. Returns source columns only."""
    salida: dict[str, str | None] = {}
    for columna in dataset.columnas:
        salida[CAMPOS_SISTEMA.get(columna, columna)] = a_texto(fila.get(columna))
    for columna in dataset.texto_libre:
        salida[columna] = ocultar_documentos(salida.get(columna))

    if dataset.nombre == "contratos":
        documento = salida.get("documento_proveedor")
        natural = es_persona_natural(salida.get("tipodocproveedor"))
        salida["proveedor_hash"] = huella(documento, sal)
        salida["es_persona_natural"] = "true" if natural else "false"
        if natural:
            salida["documento_proveedor"] = None
            salida["proveedor_adjudicado"] = NOMBRE_PERSONA_NATURAL
    return salida
