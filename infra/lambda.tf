# The packages are zip files built by scripts/build_lambda.sh. They go through S3 because the
# dbt package is larger than the 50 MB limit of a direct upload.
resource "aws_s3_object" "paquete" {
  for_each = local.paquetes

  bucket      = aws_s3_bucket.lago.id
  key         = "lambda/${each.key}.zip"
  source      = each.value
  source_hash = filemd5(each.value)
}

resource "aws_cloudwatch_log_group" "extraer" {
  name              = "/aws/lambda/${var.prefijo}-extraer"
  retention_in_days = var.dias_logs
}

resource "aws_cloudwatch_log_group" "dbt" {
  name              = "/aws/lambda/${var.prefijo}-dbt"
  retention_in_days = var.dias_logs
}

resource "aws_lambda_function" "extraer" {
  function_name    = "${var.prefijo}-extraer"
  description      = "Descarga un dataset de SECOP II (datos.gov.co) y lo guarda en bronze y silver."
  role             = aws_iam_role.extraer.arn
  runtime          = "python3.12"
  architectures    = ["x86_64"]
  handler          = "secop.lambda_extraer.handler"
  s3_bucket        = aws_s3_object.paquete["extraer"].bucket
  s3_key           = aws_s3_object.paquete["extraer"].key
  source_code_hash = filebase64sha256(local.paquetes["extraer"])
  memory_size      = var.memoria_extraer_mb
  timeout          = 900

  environment {
    variables = {
      SECOP_DESTINO       = "s3://${aws_s3_bucket.lago.id}"
      SECOP_SAL_PARAM     = aws_ssm_parameter.sal.name
      SOCRATA_TOKEN_PARAM = aws_ssm_parameter.socrata_token.name
      SECOP_VENTANA_DIAS  = tostring(var.ventana_dias)
    }
  }

  depends_on = [aws_cloudwatch_log_group.extraer, aws_iam_role_policy.extraer]
}

resource "aws_lambda_function" "dbt" {
  function_name    = "${var.prefijo}-dbt"
  description      = "Corre el proyecto dbt (historial, vistas, calidad) en Athena."
  role             = aws_iam_role.dbt.arn
  runtime          = "python3.12"
  architectures    = ["x86_64"]
  handler          = "secop.lambda_dbt.handler"
  s3_bucket        = aws_s3_object.paquete["dbt"].bucket
  s3_key           = aws_s3_object.paquete["dbt"].key
  source_code_hash = filebase64sha256(local.paquetes["dbt"])
  memory_size      = var.memoria_dbt_mb
  timeout          = 900

  environment {
    variables = {
      HOME                   = "/tmp"
      DBT_PROJECT_DIR        = "/var/task/proyecto_dbt"
      DBT_TARGET             = "athena"
      SECOP_SILVER_DATABASE  = aws_glue_catalog_database.silver.name
      SECOP_GOLD_DATABASE    = local.base_gold
      SECOP_ATHENA_WORKGROUP = aws_athena_workgroup.secop.name
      SECOP_ATHENA_RESULTS   = "s3://${aws_s3_bucket.lago.id}/athena-results/dbt/"
      SECOP_GOLD_S3          = "s3://${aws_s3_bucket.lago.id}/gold/"
    }
  }

  depends_on = [aws_cloudwatch_log_group.dbt, aws_iam_role_policy.dbt]
}
