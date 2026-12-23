#!/usr/bin/env bash
# Derruba o FIAP X inteiro da conta do Lab (o bucket de state fica):
#   1. confere a variável AWS_HABILITADO=true da org (sai 6 se não) e a conta da
#      credencial × AWS_ACCOUNT_ID da org (sai 4 se divergir);
#   2. pede para digitar o número da conta (sai 3 se não bater);
#   3. esvazia os buckets hck-fiapx-videos-* (vídeos e zips dos usuários);
#   4. terraform destroy do gateway, do hck-fiapx-infra-db e do hck-fiapx-infra-k8s,
#      nessa ordem, pelos CDs (workflow_dispatch com acao=destroy), esperando cada um.
# Os serviços não têm destroy próprio: somem com o cluster.
#
# Uso: scripts/derrubar-tudo.sh [--ref develop|main]
set -euo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/comum.sh
source "$AQUI/lib/comum.sh"

uso() {
  echo "uso: derrubar-tudo.sh [--ref develop|main]" >&2
  exit 2
}

REF="main"
while [ $# -gt 0 ]; do
  case "$1" in
    --ref) REF="${2:-}"; shift 2 || uso ;;
    *) uso ;;
  esac
done
[ -n "$REF" ] || uso
WORKFLOW_GATEWAY="${WORKFLOW_GATEWAY:-gateway.yml}"

conferir_habilitado
CONTA="$(conferir_conta)"
echo "Isto apaga TUDO do FIAP X na conta $CONTA: cluster, bancos (com os dados), filas e vídeos."
printf 'Digite o número da conta para confirmar: '
read -r digitado || digitado=""
if [ "$(printf '%s' "$digitado" | tr -d '\r[:space:]')" != "$CONTA" ]; then
  erro "confirmação não confere: nada foi apagado"
  exit 3
fi

info "esvaziando os buckets de vídeos"
for bucket in $(aws s3api list-buckets --query "Buckets[?starts_with(Name, 'hck-fiapx-videos-')].Name" --output text | tr -d '\r'); do
  info "  s3://$bucket"
  aws s3 rm "s3://$bucket" --recursive --region "$REGIAO" >/dev/null
done

if workflow_existe hck-fiapx-infra-k8s "$WORKFLOW_GATEWAY"; then
  disparar_e_esperar hck-fiapx-infra-k8s "$WORKFLOW_GATEWAY" "$REF" -f ref="$REF" -f alvo=completo -f acao=destroy
else
  aviso "$WORKFLOW_GATEWAY não existe em hck-fiapx-infra-k8s: destroy do gateway pulado"
fi
# O infra-db vive na VPC do infra-k8s: se o destroy dele falhar, o da VPC falharia também.
disparar_e_esperar hck-fiapx-infra-db cd.yml "$REF" -f ref="$REF" -f acao=destroy
disparar_e_esperar hck-fiapx-infra-k8s cd.yml "$REF" -f ref="$REF" -f acao=destroy

info "ambiente derrubado na conta $CONTA (o bucket de state hck-fiapx-tfstate-$CONTA foi mantido)"
