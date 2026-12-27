data "aws_caller_identity" "actual" {}

data "aws_partition" "actual" {}

locals {
  cuenta    = data.aws_caller_identity.actual.account_id
  particion = data.aws_partition.actual.partition
  bucket    = var.nombre_bucket != "" ? var.nombre_bucket : "${var.prefijo}-ii-lakehouse-${local.cuenta}"

  # Silver columns, generated from src/secop/config.py (python -m secop.esquemas).
  esquemas = jsondecode(file("${path.module}/esquemas.json"))

  # One extraction task per dataset; procesos ride along with contratos.
  datasets_diarios = ["contratos", "adiciones", "modificaciones", "suspensiones"]

  paquetes = {
    extraer = "${path.module}/${var.directorio_paquetes}/extraer.zip"
    dbt     = "${path.module}/${var.directorio_paquetes}/dbt.zip"
  }

  base_gold = var.crear_base_gold ? aws_glue_catalog_database.gold[0].name : var.base_gold
}
