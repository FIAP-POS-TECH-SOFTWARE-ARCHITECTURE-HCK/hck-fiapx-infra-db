data "aws_caller_identity" "current" {}

# Rede e cluster criados pelo hck-fiapx-infra-k8s, lidos do state dele no mesmo bucket.
# Os nomes dos outputs são contrato daquele repositório (outputs.tf de lá).
data "terraform_remote_state" "k8s" {
  backend = "s3"
  config = {
    bucket = "hck-fiapx-tfstate-${data.aws_caller_identity.current.account_id}"
    key    = "fiapx/infra-k8s.tfstate"
    region = var.aws_region
  }
}

data "aws_eks_cluster" "main" {
  name = local.k8s.cluster_name
}
