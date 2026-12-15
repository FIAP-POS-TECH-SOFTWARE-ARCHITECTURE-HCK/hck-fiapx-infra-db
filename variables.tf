variable "aws_region" {
  description = "Região AWS"
  type        = string
  default     = "us-east-1"
}

# Mesma lista usada pelo hck-fiapx-infra-k8s (namespaces, filas, buckets): manter em sincronia.
variable "environments" {
  description = "Ambientes que ganham bancos, Redis, tabela de notificações, chave JWT e SSM próprios"
  type        = list(string)
  default     = ["homolog", "prod"]

  validation {
    condition     = length(var.environments) > 0 && alltrue([for env in var.environments : contains(["homolog", "prod"], env)])
    error_message = "environments aceita só \"homolog\" e \"prod\"."
  }
}

variable "rds_instance_class" {
  description = "Classe da instância do RDS"
  type        = string
  default     = "db.t3.micro"
}
