from datetime import date, datetime, timedelta, timezone
import os

from dateutil.relativedelta import relativedelta

# Colombia no tiene horario de verano: UTC-5 todo el año.
ZONA_COLOMBIA = timezone(timedelta(hours=-5))

# Carpeta (o prefijo S3) donde transformacion.py escribe un Parquet por día.
SILVER_GLOB = os.getenv("SILVER_GLOB", "datos/*.parquet")


def hoy_colombia():
    return datetime.now(ZONA_COLOMBIA).date()


def ayer():
    return (hoy_colombia() - timedelta(days=1)).strftime("%Y-%m-%d")


def hoy():
    return str(hoy_colombia())


def primer_y_ultimo_dia_mes_pasado():
    hoy = hoy_colombia()
    # Primer día del mes pasado
    primer_dia = (hoy.replace(day=1) - relativedelta(months=1))
    # Último día del mes pasado = primer día de este mes - 1 día
    ultimo_dia = hoy.replace(day=1) - timedelta(days=1)
    return primer_dia, ultimo_dia


def queryEntidadesXCiudad(ciudad):
    return {
        "$select": "distinct nombre_entidad",
        "$where": f"ciudad='{ciudad}' AND orden != 'Nacional'"
    }


def queryEntidadesXDepartamento(departamento, orden):
    return {
        "$select": "distinct nombre_entidad",
        "$where": f"departamento='{departamento}' AND orden != '{orden}'"
    }


# Las consultas a Socrata ya no llevan $limit: extract.py pagina con $limit/$offset
# y un $order estable, así no se pierden filas cuando un día trae muchos contratos.

def queryFechaDeFirmaDia(dia):
    return {
        "$select": "*",
        "$where": f"fecha_de_firma between '{dia}T00:00:00' and '{dia}T23:59:59'",
        "$order": "id_contrato",
    }


def queryFechaDeFirmaMesPasado():
    primer_dia, ultimo_dia = primer_y_ultimo_dia_mes_pasado()
    return {
        "$select": "*",
        "$where": f"fecha_de_firma between '{primer_dia}T00:00:00' and '{ultimo_dia}T23:59:59'",
        "$order": "id_contrato",
    }


# Consultas locales con DuckDB sobre los Parquet diarios.
# Antes leían '{DELTA_PATH}' como texto literal (faltaba la f) y una carpeta Delta
# que el proyecto ya no escribe.

def _consultar(sql):
    import duckdb

    with duckdb.connect() as con:
        return con.execute(sql).fetchdf()


def queryTopDiezEntidadesQueMasContrataron():
    df = _consultar(f"""
        SELECT nombre_entidad, SUM(TRY_CAST(valor_del_contrato AS DOUBLE)) AS total_contratado
        FROM read_parquet('{SILVER_GLOB}')
        GROUP BY nombre_entidad
        ORDER BY total_contratado DESC
        LIMIT 10;
    """)
    print(df)


def queryTopDiezSectoresQueMasContrataron():
    df = _consultar(f"""
        SELECT COALESCE(NULLIF(TRIM(sector), ''), 'SIN_SECTOR') AS sector,
               SUM(TRY_CAST(valor_del_contrato AS DOUBLE)) AS total_contratado
        FROM read_parquet('{SILVER_GLOB}')
        GROUP BY 1
        ORDER BY total_contratado DESC
        LIMIT 10;
    """)
    print(df)


def queryPorcentajePorTipoDeContrato():
    df = _consultar(f"""
        WITH c AS (
            SELECT tipo_de_contrato, TRY_CAST(valor_del_contrato AS DOUBLE) AS valor
            FROM read_parquet('{SILVER_GLOB}')
        )
        SELECT tipo_de_contrato,
               SUM(valor) AS total_contratado,
               ROUND(100.0 * SUM(valor) / (SELECT SUM(valor) FROM c), 2) AS porcentaje
        FROM c
        GROUP BY tipo_de_contrato
        ORDER BY total_contratado DESC;
    """)
    print(df)


def querySectoresUnicos():
    df = _consultar(f"""
        SELECT DISTINCT sector
        FROM read_parquet('{SILVER_GLOB}')
        WHERE sector IS NOT NULL
        ORDER BY sector;
    """)
    print(df)


def queryNumeroDeRegistros():
    df = _consultar(f"""
        SELECT COUNT(*) AS total_registros
        FROM read_parquet('{SILVER_GLOB}');
    """)
    print(df)


if __name__ == "__main__":
    queryTopDiezEntidadesQueMasContrataron()
    queryTopDiezSectoresQueMasContrataron()
    queryPorcentajePorTipoDeContrato()
