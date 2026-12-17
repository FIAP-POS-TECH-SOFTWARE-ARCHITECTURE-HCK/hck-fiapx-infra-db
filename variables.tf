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

# ElastiCache depende do Lab liberar o serviço (spike na fase AWS). Até lá vale o
# fallback: um Redis pequeno, sem persistência, em cada namespace de ambiente.
variable "redis_modo" {
  description = "cluster (Deployment redis:7-alpine por namespace) ou elasticache (um node compartilhado, banco 0 em homolog e 1 em prod)"
  type        = string
  default     = "cluster"

  validation {
    condition     = contains(["cluster", "elasticache"], var.redis_modo)
    error_message = "redis_modo aceita \"cluster\" ou \"elasticache\"."
  }
}
