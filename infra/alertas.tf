resource "aws_sns_topic" "alertas" {
  name = "${var.prefijo}-alertas"
}

resource "aws_sns_topic_subscription" "correo" {
  count     = var.correo_alertas == "" ? 0 : 1
  topic_arn = aws_sns_topic.alertas.arn
  protocol  = "email"
  endpoint  = var.correo_alertas
}

# The workflow already sends an alert when a step fails. These alarms also catch runs that
# time out or are stopped, where the workflow cannot send anything itself.
resource "aws_cloudwatch_metric_alarm" "carga" {
  for_each = toset(["ExecutionsFailed", "ExecutionsTimedOut", "ExecutionsAborted"])

  alarm_name          = "${var.prefijo}-carga-${lower(each.key)}"
  alarm_description   = "La carga diaria de SECOP II no terminó bien (${each.key})."
  namespace           = "AWS/States"
  metric_name         = each.key
  dimensions          = { StateMachineArn = aws_sfn_state_machine.carga.arn }
  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alertas.arn]
}
