locals {
  k8s = data.terraform_remote_state.k8s.outputs

  # Um banco lógico e um usuário (mesmo nome) por serviço e ambiente:
  # "homolog/auth" => "fiapx_auth_homolog".
  servicos_com_banco = ["auth", "video"]
  bancos = {
    for par in setproduct(var.environments, local.servicos_com_banco) :
    "${par[0]}/${par[1]}" => "fiapx_${par[1]}_${par[0]}"
  }

  tags = {
    Projeto     = "fiapx"
    Repositorio = "hck-fiapx-infra-db"
  }
}
