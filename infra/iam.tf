# Least privilege: each role can touch only the prefixes and services its step needs.

locals {
  arn_bucket = aws_s3_bucket.lago.arn
  arn_glue   = "arn:${local.particion}:glue:${var.region}:${local.cuenta}"
}

data "aws_iam_policy_document" "asumir_lambda" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# --- Extraction: write bronze, silver and meta; read the two SSM parameters -----------------

resource "aws_iam_role" "extraer" {
  name               = "${var.prefijo}-extraer"
  assume_role_policy = data.aws_iam_policy_document.asumir_lambda.json
}

data "aws_iam_policy_document" "extraer" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.extraer.arn}:*"]
  }
  statement {
    sid       = "ListarBucket"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [local.arn_bucket]
  }
  statement {
    sid     = "EscribirLago"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      "${local.arn_bucket}/bronze/*",
      "${local.arn_bucket}/silver/*",
      "${local.arn_bucket}/meta/*",
    ]
  }
  statement {
    sid       = "LeerSecretos"
    actions   = ["ssm:GetParameter"]
    resources = [aws_ssm_parameter.sal.arn, aws_ssm_parameter.socrata_token.arn]
  }
}

resource "aws_iam_role_policy" "extraer" {
  name   = "extraer"
  role   = aws_iam_role.extraer.id
  policy = data.aws_iam_policy_document.extraer.json
}

# --- dbt: read silver, write gold, run queries in the project's workgroup -----------------

resource "aws_iam_role" "dbt" {
  name               = "${var.prefijo}-dbt"
  assume_role_policy = data.aws_iam_policy_document.asumir_lambda.json
}

data "aws_iam_policy_document" "dbt" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.dbt.arn}:*"]
  }
  statement {
    sid = "Athena"
    actions = [
      "athena:StartQueryExecution", "athena:GetQueryExecution", "athena:GetQueryResults",
      "athena:StopQueryExecution", "athena:GetWorkGroup", "athena:GetDataCatalog",
    ]
    resources = [
      aws_athena_workgroup.secop.arn,
      "arn:${local.particion}:athena:${var.region}:${local.cuenta}:datacatalog/AwsDataCatalog",
    ]
  }
  statement {
    sid       = "AthenaListar"
    actions   = ["athena:ListDataCatalogs", "athena:ListWorkGroups"]
    resources = ["*"]
  }
  statement {
    sid = "Glue"
    actions = [
      "glue:GetDatabase", "glue:GetDatabases", "glue:CreateDatabase",
      "glue:GetTable", "glue:GetTables", "glue:GetTableVersions",
      "glue:CreateTable", "glue:UpdateTable", "glue:DeleteTable", "glue:BatchDeleteTable",
      "glue:DeleteTableVersion", "glue:BatchDeleteTableVersion",
      "glue:GetPartition", "glue:GetPartitions", "glue:BatchGetPartition",
      "glue:BatchCreatePartition", "glue:BatchDeletePartition",
    ]
    resources = [
      "${local.arn_glue}:catalog",
      "${local.arn_glue}:database/${var.base_silver}",
      "${local.arn_glue}:database/${var.base_gold}",
      "${local.arn_glue}:table/${var.base_silver}/*",
      "${local.arn_glue}:table/${var.base_gold}/*",
    ]
  }
  statement {
    sid       = "ListarBucket"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [local.arn_bucket]
  }
  statement {
    sid       = "LeerSilver"
    actions   = ["s3:GetObject"]
    resources = ["${local.arn_bucket}/silver/*"]
  }
  statement {
    sid       = "EscribirGoldYResultados"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"]
    resources = ["${local.arn_bucket}/gold/*", "${local.arn_bucket}/athena-results/*"]
  }
}

resource "aws_iam_role_policy" "dbt" {
  name   = "dbt"
  role   = aws_iam_role.dbt.id
  policy = data.aws_iam_policy_document.dbt.json
}

# --- Step Functions: call the two Lambdas, publish failures, write its logs ---------------

resource "aws_iam_role" "flujo" {
  name = "${var.prefijo}-flujo"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "states.amazonaws.com" }
    }]
  })
}

data "aws_iam_policy_document" "flujo" {
  statement {
    sid     = "Lambdas"
    actions = ["lambda:InvokeFunction"]
    resources = [
      aws_lambda_function.extraer.arn, "${aws_lambda_function.extraer.arn}:*",
      aws_lambda_function.dbt.arn, "${aws_lambda_function.dbt.arn}:*",
    ]
  }
  statement {
    sid       = "Alertas"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alertas.arn]
  }
  statement {
    sid = "Logs"
    actions = [
      "logs:CreateLogDelivery", "logs:GetLogDelivery", "logs:UpdateLogDelivery",
      "logs:DeleteLogDelivery", "logs:ListLogDeliveries", "logs:PutResourcePolicy",
      "logs:DescribeResourcePolicies", "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "flujo" {
  name   = "flujo"
  role   = aws_iam_role.flujo.id
  policy = data.aws_iam_policy_document.flujo.json
}

# --- EventBridge Scheduler: start the workflow ---------------------------------------------

resource "aws_iam_role" "programador" {
  name = "${var.prefijo}-programador"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "scheduler.amazonaws.com" }
      Condition = { StringEquals = { "aws:SourceAccount" = local.cuenta } }
    }]
  })
}

resource "aws_iam_role_policy" "programador" {
  name = "iniciar-flujo"
  role = aws_iam_role.programador.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "states:StartExecution"
      Resource = aws_sfn_state_machine.carga.arn
    }]
  })
}
