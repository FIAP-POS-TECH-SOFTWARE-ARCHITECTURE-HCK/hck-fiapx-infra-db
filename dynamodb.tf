# Idempotência e histórico de e-mails do notification-service (um item por envio).
resource "aws_dynamodb_table" "notificacoes" {
  for_each = toset(var.environments)

  name         = "hck-fiapx-notificacoes-${each.key}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pk"
  range_key    = "sk"

  attribute {
    name = "pk"
    type = "S"
  }

  attribute {
    name = "sk"
    type = "S"
  }

  # Retenção (LGPD): o serviço grava expiraEm em epoch segundos e a AWS apaga o item.
  ttl {
    attribute_name = "expiraEm"
    enabled        = true
  }

  tags = { Ambiente = each.key }
}

resource "aws_ssm_parameter" "dynamodb_notificacoes" {
  for_each = toset(var.environments)

  name  = "/fiapx/${each.key}/dynamodb-notificacoes"
  type  = "String"
  value = aws_dynamodb_table.notificacoes[each.key].name
  tags  = { Ambiente = each.key }
}
