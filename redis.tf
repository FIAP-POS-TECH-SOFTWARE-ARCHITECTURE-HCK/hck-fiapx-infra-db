# Cache da listagem de vídeos (video-service). É só cache: o serviço segue
# funcionando sem ele, então não há persistência nem réplica.

locals {
  redis_elasticache = var.redis_modo == "elasticache"
  # Banco lógico de cada ambiente no ElastiCache compartilhado.
  redis_indice = { homolog = 0, prod = 1 }
}

# --- Modo elasticache ---

resource "aws_elasticache_subnet_group" "redis" {
  count = local.redis_elasticache ? 1 : 0

  name       = "hck-fiapx-redis"
  subnet_ids = local.k8s.public_subnet_ids
}

resource "aws_security_group" "redis" {
  count = local.redis_elasticache ? 1 : 0

  name        = "hck-fiapx-redis"
  description = "Redis do FIAP X: 6379 so a partir dos nodes do EKS"
  vpc_id      = local.k8s.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "redis_nodes" {
  count = local.redis_elasticache ? 1 : 0

  security_group_id            = aws_security_group.redis[0].id
  description                  = "Redis a partir dos nodes do EKS"
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
  referenced_security_group_id = local.k8s.cluster_security_group_id
}

resource "aws_elasticache_cluster" "redis" {
  count = local.redis_elasticache ? 1 : 0

  cluster_id           = "hck-fiapx-redis"
  engine               = "redis"
  engine_version       = "7.1"
  node_type            = "cache.t3.micro"
  num_cache_nodes      = 1
  parameter_group_name = "default.redis7"
  port                 = 6379
  subnet_group_name    = aws_elasticache_subnet_group.redis[0].name
  security_group_ids   = [aws_security_group.redis[0].id]
  apply_immediately    = true
}

# --- Modo cluster (fallback) ---

resource "kubernetes_deployment_v1" "redis" {
  for_each = local.redis_elasticache ? toset([]) : toset(var.environments)

  metadata {
    name      = "hck-fiapx-redis"
    namespace = each.key
    labels    = { app = "hck-fiapx-redis" }
  }

  spec {
    replicas = 1

    selector {
      match_labels = { app = "hck-fiapx-redis" }
    }

    template {
      metadata {
        labels = { app = "hck-fiapx-redis" }
      }

      spec {
        security_context {
          run_as_non_root = true
          run_as_user     = 999 # usuário redis da imagem
        }

        container {
          name  = "redis"
          image = "redis:7-alpine"
          # Sem persistência (nem RDB nem AOF): ao reiniciar, o cache volta vazio.
          args = ["--maxmemory", "128mb", "--maxmemory-policy", "allkeys-lru", "--save", "", "--appendonly", "no"]

          port {
            container_port = 6379
          }

          resources {
            requests = { cpu = "50m", memory = "64Mi" }
            limits   = { memory = "192Mi" }
          }

          readiness_probe {
            tcp_socket {
              port = 6379
            }
            period_seconds = 10
          }

          liveness_probe {
            tcp_socket {
              port = 6379
            }
            initial_delay_seconds = 10
            period_seconds        = 20
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "redis" {
  for_each = kubernetes_deployment_v1.redis

  metadata {
    name      = "hck-fiapx-redis"
    namespace = each.key
  }

  spec {
    type     = "ClusterIP"
    selector = { app = "hck-fiapx-redis" }

    port {
      port        = 6379
      target_port = 6379
    }
  }
}

# REDIS_URL do video-service (contratos/: tabela de configuração).
resource "aws_ssm_parameter" "redis_url" {
  for_each = toset(var.environments)

  name = "/fiapx/${each.key}/redis-url"
  type = "String"
  value = (local.redis_elasticache
    ? "redis://${aws_elasticache_cluster.redis[0].cache_nodes[0].address}:6379/${local.redis_indice[each.key]}"
    : "redis://hck-fiapx-redis:6379"
  )
  tags = { Ambiente = each.key }
}
