# Os serviços leem a configuração pelo SSM (/fiapx/<env>/...), não por estes outputs.
output "rds_endpoint" {
  value = aws_db_instance.main.address
}

output "bancos" {
  description = "Banco lógico (e usuário de mesmo nome) de cada serviço por ambiente"
  value       = local.bancos
}
