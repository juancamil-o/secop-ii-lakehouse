from extract import extraerContratosDelDia
from transformacion import transformar_datos_del_dia

DIAS_ATRAS = 2  # D-2: el portal termina de publicar un día con dos días de retraso

if __name__ == '__main__':
    if extraerContratosDelDia(DIAS_ATRAS) > 0:
        transformar_datos_del_dia(
            dias_retro=DIAS_ATRAS,
            json_path="datosDeHoy.json",
            out_dir="s3://proyecto-secop/processed/",   # <-- S3
            out_format="parquet",                   # parquet recomendado
        )
