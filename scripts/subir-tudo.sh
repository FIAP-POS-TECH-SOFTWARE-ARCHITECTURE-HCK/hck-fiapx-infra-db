#!/usr/bin/env bash
# Sobe o FIAP X inteiro numa conta do Lab, na ordem das dependências, disparando os
# CDs pelo GitHub Actions e esperando cada um:
#   1. confere a variável AWS_HABILITADO=true da org (sai 6 se não) e a conta da
#      credencial × AWS_ACCOUNT_ID da org (sai 4 se divergir);
#   2. CD do hck-fiapx-infra-k8s (rede, EKS, S3, mensageria, add-ons);
#   3. nodes Ready (reboot se nenhum voltar em 5 min; sai 5 se nem assim);
#   4. CD do hck-fiapx-infra-db;
#   5. gateway só com a API e os SSM (alvo=api), para o jwt-issuer existir;
#   6. CDs de auth, video, processor, notification e web, por ambiente;
#      depois o gateway completo (alvo=completo), com o smoke nesses ambientes;
#   7. imprime as URLs.
# Workflow que ainda não existe num repositório é pulado com aviso.
#
# Uso: scripts/subir-tudo.sh [--ref develop|main] [--ambientes homolog,prod]
# Precisa de gh autenticado (com acesso à org), aws com a credencial do Lab e kubectl.
set -euo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/comum.sh
source "$AQUI/lib/comum.sh"

uso() {
  echo "uso: subir-tudo.sh [--ref develop|main] [--ambientes homolog,prod]" >&2
  exit 2
}

REF="main"
AMBIENTES="homolog,prod"
while [ $# -gt 0 ]; do
  case "$1" in
    --ref) REF="${2:-}"; shift 2 || uso ;;
    --ambientes) AMBIENTES="${2:-}"; shift 2 || uso ;;
    -h | --help) uso ;;
    *) uso ;;
  esac
done
[ -n "$REF" ] || uso
IFS=',' read -r -a LISTA_AMBIENTES <<<"$AMBIENTES"
[ "${#LISTA_AMBIENTES[@]}" -gt 0 ] || uso
for env in "${LISTA_AMBIENTES[@]}"; do
  case "$env" in homolog | prod) ;; *) uso ;; esac
done

SERVICOS=(auth-service video-service processor notification-service web)
WORKFLOW_GATEWAY="${WORKFLOW_GATEWAY:-gateway.yml}"

# Dispara se o workflow existe; senão avisa e segue (ex.: gateway antes de existir).
etapa() {
  local repo="$1" workflow="$2"
  if ! workflow_existe "$repo" "$workflow"; then
    aviso "$workflow não existe em $repo: etapa pulada"
    return 0
  fi
  disparar_e_esperar "$@"
}

conferir_habilitado
CONTA="$(conferir_conta)"
info "conta $CONTA confere com AWS_ACCOUNT_ID; ref $REF; ambientes ${LISTA_AMBIENTES[*]}"

etapa hck-fiapx-infra-k8s cd.yml "$REF" -f ref="$REF" -f acao=apply
conferir_nodes || exit 5
etapa hck-fiapx-infra-db cd.yml "$REF" -f ref="$REF" -f acao=apply
etapa hck-fiapx-infra-k8s "$WORKFLOW_GATEWAY" "$REF" -f ref="$REF" -f alvo=api
for servico in "${SERVICOS[@]}"; do
  for env in "${LISTA_AMBIENTES[@]}"; do
    etapa "hck-fiapx-$servico" cd.yml "$REF" -f ambiente="$env"
  done
done
# Smoke da borda só nos ambientes que acabaram de receber os serviços.
etapa hck-fiapx-infra-k8s "$WORKFLOW_GATEWAY" "$REF" -f ref="$REF" -f alvo=completo -f smoke="$AMBIENTES"

echo
info "ambiente no ar"
for env in "${LISTA_AMBIENTES[@]}"; do
  url="$(aws ssm get-parameter --region "$REGIAO" --name "/fiapx/$env/web-url" --query Parameter.Value --output text 2>/dev/null | tr -d '\r')" || url=""
  echo "  $env: ${url:-<sem /fiapx/$env/web-url: o gateway ainda não gravou a URL>}"
done
echo "  Grafana: kubectl port-forward svc/kube-prometheus-stack-grafana 3005:80 -n monitoramento  (http://localhost:3005)"
echo "           senha: aws ssm get-parameter --name /fiapx/grafana-admin-password --with-decryption --query Parameter.Value --output text"
echo "  Mailpit: kubectl port-forward svc/hck-fiapx-mailpit 8025:8025 -n homolog  (http://localhost:8025)"
