# Chave de assinatura dos tokens do auth-service (RS256), uma por ambiente: um token
# de homolog nunca vale em prod. A chave fica no state (bucket privado, criptografado
# e versionado): risco aceito para não depender de um passo manual a cada conta nova.
# O /fiapx/<env>/jwt-issuer é gravado pelo API Gateway, quando a URL dele existir.
resource "tls_private_key" "jwt" {
  for_each = toset(var.environments)

  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "aws_ssm_parameter" "jwt_private_key" {
  for_each = toset(var.environments)

  name  = "/fiapx/${each.key}/jwt-private-key"
  type  = "SecureString"
  tier  = "Standard"
  value = tls_private_key.jwt[each.key].private_key_pem_pkcs8
  tags  = { Ambiente = each.key }
}
