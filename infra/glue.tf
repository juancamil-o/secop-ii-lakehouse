resource "aws_glue_catalog_database" "silver" {
  name        = var.base_silver
  description = "SECOP II: datos tal como llegan de datos.gov.co, en texto (silver)."
}

resource "aws_glue_catalog_database" "gold" {
  count       = var.crear_base_gold ? 1 : 0
  name        = var.base_gold
  description = "SECOP II: historial de contratos, vistas y calidad de datos (dbt)."
}

# Silver tables. Partition projection on fecha_corte: Athena computes the partitions from the
# folder names, so there is no crawler and nothing to register after each run.
resource "aws_glue_catalog_table" "silver" {
  for_each = local.esquemas

  name          = each.key
  database_name = aws_glue_catalog_database.silver.name
  table_type    = "EXTERNAL_TABLE"

  parameters = {
    "classification"                       = "parquet"
    "EXTERNAL"                             = "TRUE"
    "projection.enabled"                   = "true"
    "projection.fecha_corte.type"          = "date"
    "projection.fecha_corte.format"        = "yyyy-MM-dd"
    "projection.fecha_corte.range"         = "2026-01-01,NOW"
    "projection.fecha_corte.interval"      = "1"
    "projection.fecha_corte.interval.unit" = "DAYS"
    "storage.location.template"            = "s3://${aws_s3_bucket.lago.id}/silver/${each.key}/fecha_corte=$${fecha_corte}/"
  }

  partition_keys {
    name = "fecha_corte"
    type = "string"
  }

  storage_descriptor {
    location      = "s3://${aws_s3_bucket.lago.id}/silver/${each.key}/"
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"

    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
    }

    # Every column is text on purpose: dbt types them with TRY_CAST.
    dynamic "columns" {
      for_each = each.value
      content {
        name = columns.value
        type = "string"
      }
    }
  }
}
