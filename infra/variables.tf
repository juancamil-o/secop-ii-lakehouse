variable "region" {
  description = "AWS region for every resource."
  type        = string
  default     = "us-east-1"
}

variable "prefijo" {
  description = "Prefix for resource names. Change it to deploy a second copy next to the first."
  type        = string
  default     = "secop"
}

variable "nombre_bucket" {
  description = "Data lake bucket. Empty: <prefijo>-ii-lakehouse-<account id>."
  type        = string
  default     = ""
}

variable "base_silver" {
  description = "Glue database for the typed-as-text tables written by the extractor."
  type        = string
  default     = "secop_silver"
}

variable "base_gold" {
  description = <<-EOT
    Glue database where dbt writes history, views and quality tables. The default is a new
    database, so the original views keep working. Set it to "secop_gold" (and
    crear_base_gold = false) to replace the original views: same names and columns.
  EOT
  type        = string
  default     = "secop_gold_v2"
}

variable "crear_base_gold" {
  description = "Create base_gold. Use false when it already exists (for example secop_gold)."
  type        = bool
  default     = true
}

variable "horario" {
  description = "When the daily load runs (EventBridge Scheduler, America/Bogota time)."
  type        = string
  default     = "cron(0 6 * * ? *)"
}

variable "ventana_dias" {
  description = "Days the daily window looks back. Windows overlap on purpose; dbt removes repeats."
  type        = number
  default     = 3
}

variable "limite_gb_por_consulta" {
  description = "Athena stops any query of the workgroup that scans more than this."
  type        = number
  default     = 10
}

variable "memoria_extraer_mb" {
  description = "Memory of the extraction Lambda."
  type        = number
  default     = 2048
}

variable "memoria_dbt_mb" {
  description = "Memory of the dbt Lambda."
  type        = number
  default     = 2048
}

variable "dias_logs" {
  description = "Days CloudWatch keeps the logs."
  type        = number
  default     = 30
}

variable "correo_alertas" {
  description = "Email that receives failure alerts (AWS sends a confirmation first). Empty: none."
  type        = string
  default     = ""
}

variable "directorio_paquetes" {
  description = "Folder with extraer.zip and dbt.zip, built by scripts/build_lambda.sh."
  type        = string
  default     = "../build"
}
