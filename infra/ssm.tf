# Secrets live in SSM, not in Terraform state: these start with a placeholder and Terraform
# never overwrites the real value (ignore_changes). Set them once after the first apply:
#   aws ssm put-parameter --name /secop/sal --type SecureString --overwrite \
#     --value "$(openssl rand -hex 32)"
#   aws ssm put-parameter --name /secop/socrata_token --type SecureString --overwrite \
#     --value "<app token from datos.gov.co>"
# The salt keys the hash of natural persons' documents. Keep it: a new salt gives new hashes,
# and transfers (cesiones) are found by comparing hashes over time.
resource "aws_ssm_parameter" "sal" {
  name        = "/${var.prefijo}/sal"
  description = "Clave del hash (HMAC) de los documentos de personas naturales."
  type        = "SecureString"
  value       = "sin-configurar"

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "socrata_token" {
  name        = "/${var.prefijo}/socrata_token"
  description = "App token de datos.gov.co (opcional; sin token el límite de consultas es menor)."
  type        = "SecureString"
  value       = "sin-token"

  lifecycle {
    ignore_changes = [value]
  }
}
