# Cria os bancos e usuários de cada serviço (sql/bootstrap.sql.tftpl) com um Job
# dentro do cluster: o RDS continua privado, sem abrir a 5432 para o runner do CD.
# O nome do Job leva um hash do SQL e do endpoint, então ele é recriado (e roda de
# novo) quando um banco, uma senha ou o RDS mudam. O SQL é idempotente.

locals {
  bootstrap_sql = templatefile("${path.module}/sql/bootstrap.sql.tftpl", {
    bancos = [for chave, nome in local.bancos : { nome = nome, senha = random_password.usuario[chave].result }]
  })
  bootstrap_hash = substr(sha256("${local.bootstrap_sql}|${aws_db_instance.main.address}"), 0, 10)
}

# SQL (tem as senhas) e senha do master num Secret, nunca na spec do pod.
resource "kubernetes_secret_v1" "bootstrap" {
  metadata {
    name      = "hck-fiapx-db-bootstrap"
    namespace = "plataforma"
  }

  data = {
    "bootstrap.sql" = local.bootstrap_sql
    PGPASSWORD      = random_password.master.result
  }
}

resource "kubernetes_job_v1" "bootstrap" {
  metadata {
    name      = "hck-fiapx-db-bootstrap-${local.bootstrap_hash}"
    namespace = "plataforma"
    labels    = { app = "hck-fiapx-db-bootstrap" }
  }

  spec {
    backoff_limit = 4

    template {
      metadata {
        labels = { app = "hck-fiapx-db-bootstrap" }
      }

      spec {
        restart_policy = "Never"

        security_context {
          run_as_non_root = true
          run_as_user     = 70 # usuário postgres da imagem alpine
        }

        container {
          name  = "psql"
          image = "postgres:17-alpine"
          command = [
            "psql",
            "host=${aws_db_instance.main.address} port=5432 dbname=postgres user=${aws_db_instance.main.username} sslmode=require",
            "-v", "ON_ERROR_STOP=1", "-q", "-f", "/sql/bootstrap.sql",
          ]

          env {
            name = "PGPASSWORD"
            value_from {
              secret_key_ref {
                name = kubernetes_secret_v1.bootstrap.metadata[0].name
                key  = "PGPASSWORD"
              }
            }
          }

          volume_mount {
            name       = "sql"
            mount_path = "/sql"
            read_only  = true
          }

          resources {
            requests = { cpu = "50m", memory = "64Mi" }
            limits   = { memory = "128Mi" }
          }
        }

        volume {
          name = "sql"
          secret {
            secret_name = kubernetes_secret_v1.bootstrap.metadata[0].name
            items {
              key  = "bootstrap.sql"
              path = "bootstrap.sql"
            }
          }
        }
      }
    }
  }

  # O apply só termina com os bancos criados; falha no SQL falha o apply.
  wait_for_completion = true
  timeouts {
    create = "10m"
    update = "10m"
  }
}
