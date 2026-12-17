# O bucket não fica aqui: depende da conta da sessão do Academy.
# Ele entra no init por -backend-config, calculado pelo sts:
#   terraform init -backend-config="$(scripts/backend.sh)"
terraform {
  backend "s3" {
    key          = "fiapx/infra-db.tfstate"
    region       = "us-east-1"
    use_lockfile = true
  }
}
