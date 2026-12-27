resource "aws_cloudwatch_log_group" "flujo" {
  name              = "/aws/vendedlogs/states/${var.prefijo}-carga"
  retention_in_days = var.dias_logs
}

resource "aws_sfn_state_machine" "carga" {
  name     = "${var.prefijo}-carga"
  role_arn = aws_iam_role.flujo.arn

  definition = templatefile("${path.module}/flujo.asl.json", {
    extraer_arn = aws_lambda_function.extraer.arn
    dbt_arn     = aws_lambda_function.dbt.arn
    alertas_arn = aws_sns_topic.alertas.arn
  })

  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.flujo.arn}:*"
    include_execution_data = false
    level                  = "ERROR"
  }
}

# Every day at 06:00 Colombia time: the window of the last days for each dataset, then dbt.
resource "aws_scheduler_schedule" "diario" {
  name                         = "${var.prefijo}-diario"
  description                  = "Carga diaria de SECOP II."
  schedule_expression          = var.horario
  schedule_expression_timezone = "America/Bogota"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_sfn_state_machine.carga.arn
    role_arn = aws_iam_role.programador.arn
    input    = jsonencode({ tareas = [for d in local.datasets_diarios : { dataset = d }] })

    retry_policy {
      maximum_retry_attempts = 2
    }
  }
}
