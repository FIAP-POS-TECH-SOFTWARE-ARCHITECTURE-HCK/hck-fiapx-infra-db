# DATABASE_URL de cada serviço (contratos/: tabela de configuração), lida pelo CD dos serviços.
resource "aws_ssm_parameter" "database_url" {
  for_each = local.bancos

  name  = "/fiapx/${each.key}/database-url"
  type  = "SecureString"
  value = "postgresql://${each.value}:${random_password.usuario[each.key].result}@${aws_db_instance.main.address}:5432/${each.value}?schema=public&sslmode=require"
  tags  = { Ambiente = split("/", each.key)[0] }
}
