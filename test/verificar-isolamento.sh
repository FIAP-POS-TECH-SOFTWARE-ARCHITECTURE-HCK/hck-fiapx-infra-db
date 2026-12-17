#!/usr/bin/env bash
# Confere que cada serviço só entra no próprio banco: lê as DATABASE_URL do SSM
# e roda psql num pod temporário dentro do cluster (o RDS é privado).
#   - URL do auth e URL do video: SELECT 1 funciona;
#   - usuário do auth no banco do video (e vice-versa): permission denied for database.
#
# Uso: test/verificar-isolamento.sh <homolog|prod>
#
# Variáveis:
#   ISOLAMENTO_EXECUTOR=kubectl|docker  onde roda o psql (padrão kubectl, namespace plataforma;
#                                       docker serve para conferir contra um Postgres local)
#   ISOLAMENTO_DOCKER_ARGS              argumentos extras do docker run (ex.: --network container:pg)
set -euo pipefail

AMBIENTE="${1:-}"
case "$AMBIENTE" in
  homolog | prod) ;;
  *)
    echo "uso: verificar-isolamento.sh <homolog|prod>" >&2
    exit 2
    ;;
esac
EXECUTOR="${ISOLAMENTO_EXECUTOR:-kubectl}"
IMAGEM="postgres:17-alpine"

ler_ssm() {
  aws ssm get-parameter --name "$1" --with-decryption --query Parameter.Value --output text | tr -d '\r\n'
}

# Troca só o banco da URL, mantendo usuário e senha: .../<banco>?... → .../<outro>?...
trocar_banco() {
  printf '%s' "$1" | sed -E "s#/[^/?]+\?#/$2?#"
}

# A DATABASE_URL é do Prisma: o parâmetro schema= não existe na libpq e o psql o recusa.
url_libpq() {
  printf '%s' "$1" | sed -E -e 's/([?&])schema=[^&]*&?/\1/' -e 's/[?&]$//'
}

# Roda "SELECT 1" com a URL dada e devolve stdout+stderr do psql; o status é o do psql.
# A URL vai por variável de ambiente, nunca na linha de comando do psql.
consultar() {
  local url
  url="$(url_libpq "$1")"
  # shellcheck disable=SC2016 # $URL expande dentro do container, não aqui
  local cmd='psql "$URL" -v ON_ERROR_STOP=1 -tAc "SELECT 1" 2>&1'
  case "$EXECUTOR" in
    kubectl)
      kubectl run "hck-fiapx-isolamento-$$-$RANDOM" -n plataforma --rm -i --quiet --restart=Never \
        --image="$IMAGEM" --env="URL=$url" --command -- sh -c "$cmd"
      ;;
    docker)
      # shellcheck disable=SC2086 # argumentos extras separados por espaço de propósito
      docker run --rm -i -e URL="$url" ${ISOLAMENTO_DOCKER_ARGS:-} "$IMAGEM" sh -c "$cmd"
      ;;
    *)
      echo "ISOLAMENTO_EXECUTOR inválido: $EXECUTOR" >&2
      return 2
      ;;
  esac
}

falhas=0
ok() { printf 'ok   - %s\n' "$1"; }
falha() {
  falhas=$((falhas + 1))
  printf 'FAIL - %s\n       %s\n' "$1" "$2"
}

URL_AUTH="$(ler_ssm "/fiapx/$AMBIENTE/auth/database-url")"
URL_VIDEO="$(ler_ssm "/fiapx/$AMBIENTE/video/database-url")"
BANCO_AUTH="fiapx_auth_$AMBIENTE"
BANCO_VIDEO="fiapx_video_$AMBIENTE"

for servico in auth video; do
  if [ "$servico" = auth ]; then url="$URL_AUTH"; else url="$URL_VIDEO"; fi
  if saida="$(consultar "$url")" && [ "$(printf '%s' "$saida" | tr -d '\r[:space:]')" = 1 ]; then
    ok "$servico conecta no próprio banco"
  else
    falha "$servico conecta no próprio banco" "$saida"
  fi
done

checar_negado() {
  local descricao="$1" url="$2" saida
  if saida="$(consultar "$url")"; then
    falha "$descricao" "conectou (deveria ser negado): $saida"
  elif grep -q 'permission denied for database' <<<"$saida"; then
    ok "$descricao"
  else
    falha "$descricao" "falhou por outro motivo: $saida"
  fi
}
checar_negado "usuário do auth no banco do video é negado" "$(trocar_banco "$URL_AUTH" "$BANCO_VIDEO")"
checar_negado "usuário do video no banco do auth é negado" "$(trocar_banco "$URL_VIDEO" "$BANCO_AUTH")"

if [ "$falhas" -ne 0 ]; then
  echo "isolamento $AMBIENTE: $falhas falha(s)" >&2
  exit 1
fi
echo "isolamento $AMBIENTE ok"
