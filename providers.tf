terraform {
  # >= 1.11: o backend S3 usa use_lockfile (lock nativo no bucket, sem DynamoDB).
  # O CI e o CD fixam a 1.15.9.
  required_version = ">= 1.11.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.33"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
  default_tags {
    tags = local.tags
  }
}

# Cluster do hck-fiapx-infra-k8s, que precisa estar no ar antes deste apply.
# Autenticação pelo `aws eks get-token` (exec plugin): nenhuma credencial do
# cluster fica no state.
provider "kubernetes" {
  host                   = data.aws_eks_cluster.main.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.main.certificate_authority[0].data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", data.aws_eks_cluster.main.name, "--region", var.aws_region]
  }
}
