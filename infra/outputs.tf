output "bucket" {
  description = "Data lake bucket."
  value       = aws_s3_bucket.lago.id
}

output "flujo" {
  description = "Step Functions workflow that runs the load."
  value       = aws_sfn_state_machine.carga.arn
}

output "workgroup_athena" {
  description = "Athena workgroup (use it in Metabase too, to keep the scan limit)."
  value       = aws_athena_workgroup.secop.name
}

output "base_silver" {
  value = aws_glue_catalog_database.silver.name
}

output "base_gold" {
  value = local.base_gold
}

output "siguientes_pasos" {
  description = "What to run after the first apply."
  value       = <<-EOT
    1. Salt for the contractor hash (once, keep it):
       aws ssm put-parameter --name ${aws_ssm_parameter.sal.name} --type SecureString --overwrite --value "$(openssl rand -hex 32)"
    2. Optional app token from datos.gov.co:
       aws ssm put-parameter --name ${aws_ssm_parameter.socrata_token.name} --type SecureString --overwrite --value "<token>"
    3. Backfill from 2026-01-01 (weekly tasks, then dbt):
       python scripts/backfill_entrada.py --desde 2026-01-01 > backfill.json
       aws stepfunctions start-execution --state-machine-arn ${aws_sfn_state_machine.carga.arn} --input file://backfill.json
  EOT
}
