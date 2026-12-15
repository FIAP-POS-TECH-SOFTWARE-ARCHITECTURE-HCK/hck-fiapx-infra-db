# Testes do plan sem AWS: providers falsos (mock_provider) e remote state fixo.
# Conferem nomes do contrato (SSM, bancos, tabelas) e as configurações de rede.
# Rodar: terraform init -backend=false && terraform test

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
  mock_data "aws_eks_cluster" {
    defaults = {
      endpoint = "https://exemplo.eks.amazonaws.com"
      certificate_authority = [{
        data = "Y2VydGlmaWNhZG8="
      }]
    }
  }
  mock_resource "aws_db_instance" {
    defaults = {
      address = "hck-fiapx-db.abc123.us-east-1.rds.amazonaws.com"
    }
  }
}

mock_provider "kubernetes" {}
mock_provider "random" {}
mock_provider "tls" {}

# Outputs do hck-fiapx-infra-k8s (fiapx/infra-k8s.tfstate).
override_data {
  target = data.terraform_remote_state.k8s
  values = {
    outputs = {
      cluster_name              = "hck-fiapx-eks"
      vpc_id                    = "vpc-0123456789abcdef0"
      vpc_cidr_block            = "10.0.0.0/16"
      public_subnet_ids         = ["subnet-0aaaaaaaaaaaaaaa1", "subnet-0bbbbbbbbbbbbbbb2"]
      cluster_security_group_id = "sg-0eks0000000000001"
    }
  }
}

run "rds_e_ssm_de_banco" {
  command = apply

  assert {
    condition     = data.terraform_remote_state.k8s.config.bucket == "hck-fiapx-tfstate-123456789012" && data.terraform_remote_state.k8s.config.key == "fiapx/infra-k8s.tfstate"
    error_message = "remote state do infra-k8s no bucket da conta, key fiapx/infra-k8s.tfstate"
  }

  assert {
    condition = (
      aws_db_instance.main.identifier == "hck-fiapx-db"
      && aws_db_instance.main.engine == "postgres" && aws_db_instance.main.engine_version == "17"
      && aws_db_instance.main.instance_class == "db.t3.micro"
      && aws_db_instance.main.allocated_storage == 20 && aws_db_instance.main.storage_type == "gp3"
      && aws_db_instance.main.storage_encrypted
      && !aws_db_instance.main.publicly_accessible
    )
    error_message = "RDS hck-fiapx-db: PostgreSQL 17, db.t3.micro, 20 GB gp3, criptografado e privado"
  }

  assert {
    condition     = toset(aws_db_subnet_group.main.subnet_ids) == toset(["subnet-0aaaaaaaaaaaaaaa1", "subnet-0bbbbbbbbbbbbbbb2"]) && aws_security_group.rds.vpc_id == "vpc-0123456789abcdef0"
    error_message = "RDS nas subnets e na VPC do infra-k8s"
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.rds_nodes.from_port == 5432 && aws_vpc_security_group_ingress_rule.rds_nodes.to_port == 5432
      && aws_vpc_security_group_ingress_rule.rds_nodes.referenced_security_group_id == "sg-0eks0000000000001"
      && aws_vpc_security_group_ingress_rule.rds_nodes.cidr_ipv4 == null
    )
    error_message = "5432 liberada só para o security group dos nodes do EKS"
  }

  assert {
    condition = alltrue([for p in concat([random_password.master], values(random_password.usuario)) :
    p.length == 32 && p.special && p.override_special == "-_"])
    error_message = "senhas com 32 caracteres e só - e _ como especiais (não quebram a URL)"
  }

  assert {
    condition = toset([for p in aws_ssm_parameter.database_url : p.name]) == toset([
      "/fiapx/homolog/auth/database-url", "/fiapx/prod/auth/database-url",
      "/fiapx/homolog/video/database-url", "/fiapx/prod/video/database-url",
    ])
    error_message = "SSM /fiapx/<env>/<servico>/database-url de auth e video nos 2 ambientes"
  }

  assert {
    condition = (
      alltrue([for p in aws_ssm_parameter.database_url : p.type == "SecureString"])
      && aws_ssm_parameter.database_url["homolog/auth"].value == "postgresql://fiapx_auth_homolog:${random_password.usuario["homolog/auth"].result}@hck-fiapx-db.abc123.us-east-1.rds.amazonaws.com:5432/fiapx_auth_homolog?schema=public&sslmode=require"
      && aws_ssm_parameter.database_url["prod/video"].value == "postgresql://fiapx_video_prod:${random_password.usuario["prod/video"].result}@hck-fiapx-db.abc123.us-east-1.rds.amazonaws.com:5432/fiapx_video_prod?schema=public&sslmode=require"
    )
    error_message = "DATABASE_URL SecureString no formato postgresql://<usuario>:<senha>@<host>:5432/<banco>?schema=public&sslmode=require"
  }
}

run "bootstrap_dos_bancos" {
  command = apply

  assert {
    condition = alltrue([for banco in ["fiapx_auth_homolog", "fiapx_auth_prod", "fiapx_video_homolog", "fiapx_video_prod"] :
      strcontains(kubernetes_secret_v1.bootstrap.data["bootstrap.sql"], "CREATE DATABASE %I OWNER %I', '${banco}', '${banco}'")
      && strcontains(kubernetes_secret_v1.bootstrap.data["bootstrap.sql"], "REVOKE ALL ON DATABASE ${banco} FROM PUBLIC;")
    ])
    error_message = "SQL cria os 4 bancos com dono de mesmo nome e tira o acesso de PUBLIC"
  }

  assert {
    condition     = strcontains(kubernetes_secret_v1.bootstrap.data["bootstrap.sql"], "PASSWORD '${random_password.usuario["homolog/auth"].result}'")
    error_message = "a senha do usuário no SQL é a mesma da DATABASE_URL"
  }

  assert {
    condition = (
      kubernetes_secret_v1.bootstrap.metadata[0].namespace == "plataforma"
      && kubernetes_job_v1.bootstrap.metadata[0].namespace == "plataforma"
      && startswith(kubernetes_job_v1.bootstrap.metadata[0].name, "hck-fiapx-db-bootstrap-")
      && kubernetes_job_v1.bootstrap.wait_for_completion
    )
    error_message = "Job hck-fiapx-db-bootstrap-<hash> no namespace plataforma, com o apply esperando o fim"
  }

  assert {
    condition = (
      kubernetes_job_v1.bootstrap.spec[0].template[0].spec[0].container[0].image == "postgres:17-alpine"
      && strcontains(join(" ", kubernetes_job_v1.bootstrap.spec[0].template[0].spec[0].container[0].command), "host=hck-fiapx-db.abc123.us-east-1.rds.amazonaws.com")
      && strcontains(join(" ", kubernetes_job_v1.bootstrap.spec[0].template[0].spec[0].container[0].command), "sslmode=require")
      && !strcontains(join(" ", kubernetes_job_v1.bootstrap.spec[0].template[0].spec[0].container[0].command), random_password.master.result)
    )
    error_message = "psql do postgres:17-alpine no endpoint do RDS com TLS, sem senha na linha de comando"
  }
}
