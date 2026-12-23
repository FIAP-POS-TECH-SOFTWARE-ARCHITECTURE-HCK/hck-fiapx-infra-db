#!/usr/bin/env bash
# Testes do derrubar-tudo.sh sem rede: gh, aws e kubectl falsos (falsos.sh).
# Uso: bash scripts/test/derrubar-tudo.test.sh
set -uo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$(cd "$AQUI/.." && pwd)/derrubar-tudo.sh"
# shellcheck source=falsos.sh
source "$AQUI/falsos.sh"

falhas=0
total=0
ok() { total=$((total + 1)); printf 'ok   - %s\n' "$1"; }
falha() { total=$((total + 1)); falhas=$((falhas + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

FALSOS="$(mktemp -d)"
trap 'rm -rf "$FALSOS"' EXIT
criar_falsos "$FALSOS"

# Uso: rodar <texto digitado> [opções]
rodar() {
  local digitado="$1"
  shift
  export FAKE_LOG="$FALSOS/chamadas.log"
  rm -f "$FAKE_LOG" "$FAKE_LOG".*
  : > "$FAKE_LOG"
  SAIDA="$(printf '%s\n' "$digitado" | PATH="$FALSOS:$PATH" INTERVALO=0 bash "$SCRIPT" "$@" 2>&1)"
  STATUS=$?
  RUNS="$(cat "$FAKE_LOG.runs" 2>/dev/null)"
}

export GH_FAKE_CONTA=123456789012 AWS_FAKE_CONTA=123456789012
export AWS_FAKE_BUCKETS=$'hck-fiapx-videos-homolog-123456789012\thck-fiapx-videos-prod-123456789012'

# 1. confirmação errada → sai 3 sem apagar nada
rodar 123
if [ "$STATUS" -eq 3 ] && [ -z "$RUNS" ] && ! grep -q 's3 rm' "$FAKE_LOG"; then
  ok "confirmação diferente da conta: sai 3 sem esvaziar bucket nem disparar destroy"
else
  falha "confirmação diferente da conta: sai 3 sem esvaziar bucket nem disparar destroy" "status=$STATUS runs=$RUNS"
fi

# 1b. AWS_HABILITADO desligado → sai 6 sem esvaziar bucket nem disparar destroy
GH_FAKE_HABILITADO=false rodar 123456789012
if [ "$STATUS" -eq 6 ] && [ -z "$RUNS" ] && ! grep -q 's3 rm' "$FAKE_LOG" && grep -q 'AWS_HABILITADO' <<<"$SAIDA"; then
  ok "AWS_HABILITADO desligado: sai 6 sem esvaziar bucket nem disparar destroy"
else
  falha "AWS_HABILITADO desligado: sai 6 sem esvaziar bucket nem disparar destroy" "status=$STATUS runs=$RUNS saida=$SAIDA"
fi

# 2. conta divergente da org → sai 4 antes de perguntar
AWS_FAKE_CONTA=999999999999 rodar 999999999999
if [ "$STATUS" -eq 4 ] && [ -z "$RUNS" ] && ! grep -q 's3 rm' "$FAKE_LOG"; then
  ok "conta divergente da AWS_ACCOUNT_ID: sai 4 sem fazer nada"
else
  falha "conta divergente da AWS_ACCOUNT_ID: sai 4 sem fazer nada" "status=$STATUS runs=$RUNS"
fi

# 3. confirmado → esvazia os buckets de vídeos e destrói gateway, infra-db e infra-k8s nessa ordem
rodar 123456789012 --ref develop
ESPERADO="hck-fiapx-infra-k8s gateway.yml ref=develop alvo=completo acao=destroy
hck-fiapx-infra-db cd.yml ref=develop acao=destroy
hck-fiapx-infra-k8s cd.yml ref=develop acao=destroy"
if [ "$STATUS" -eq 0 ] && [ "$RUNS" = "$ESPERADO" ] \
  && grep -q 'aws s3 rm s3://hck-fiapx-videos-homolog-123456789012 --recursive' "$FAKE_LOG" \
  && grep -q 'aws s3 rm s3://hck-fiapx-videos-prod-123456789012 --recursive' "$FAKE_LOG"; then
  ok "esvazia hck-fiapx-videos-* e destrói gateway → infra-db → infra-k8s"
else
  falha "esvazia hck-fiapx-videos-* e destrói gateway → infra-db → infra-k8s" "status=$STATUS runs:
$RUNS
saida: $SAIDA"
fi

# 4. buckets esvaziados antes do primeiro destroy
primeiro_rm="$(grep -n 's3 rm' "$FAKE_LOG" | head -1 | cut -d: -f1)"
primeiro_run="$(grep -n 'gh workflow run' "$FAKE_LOG" | head -1 | cut -d: -f1)"
if [ -n "$primeiro_rm" ] && [ -n "$primeiro_run" ] && [ "$primeiro_rm" -lt "$primeiro_run" ]; then
  ok "buckets esvaziados antes de qualquer destroy"
else
  falha "buckets esvaziados antes de qualquer destroy" "rm=$primeiro_rm run=$primeiro_run"
fi

# 5. falha no destroy do infra-db → não destrói o infra-k8s (o RDS ficaria órfão na VPC)
GH_FAKE_FALHA="hck-fiapx-infra-db:cd.yml" rodar 123456789012
if [ "$STATUS" -ne 0 ] && ! grep -q 'hck-fiapx-infra-k8s cd.yml' <<<"$RUNS"; then
  ok "falha no destroy do infra-db: para antes do infra-k8s"
else
  falha "falha no destroy do infra-db: para antes do infra-k8s" "status=$STATUS runs=$RUNS"
fi

# 6. gateway ainda não existe → pula e segue
GH_FAKE_SEM_WORKFLOW="hck-fiapx-infra-k8s:gateway.yml" rodar 123456789012
if [ "$STATUS" -eq 0 ] && ! grep -q 'gateway.yml' <<<"$RUNS" && grep -q 'hck-fiapx-infra-k8s cd.yml' <<<"$RUNS"; then
  ok "gateway ausente: pula e segue"
else
  falha "gateway ausente: pula e segue" "status=$STATUS runs=$RUNS"
fi

printf '\n%d/%d passaram\n' "$((total - falhas))" "$total"
[ "$falhas" -eq 0 ]
