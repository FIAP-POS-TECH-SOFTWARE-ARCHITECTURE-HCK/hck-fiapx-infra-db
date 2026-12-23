#!/usr/bin/env bash
# Testes do subir-tudo.sh sem rede: gh, aws e kubectl falsos (falsos.sh).
# Uso: bash scripts/test/subir-tudo.test.sh
set -uo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$(cd "$AQUI/.." && pwd)/subir-tudo.sh"
# shellcheck source=falsos.sh
source "$AQUI/falsos.sh"

falhas=0
total=0
ok() { total=$((total + 1)); printf 'ok   - %s\n' "$1"; }
falha() { total=$((total + 1)); falhas=$((falhas + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

FALSOS="$(mktemp -d)"
trap 'rm -rf "$FALSOS"' EXIT
criar_falsos "$FALSOS"

rodar() {
  export FAKE_LOG="$FALSOS/chamadas.log"
  rm -f "$FAKE_LOG" "$FAKE_LOG".*
  : > "$FAKE_LOG"
  SAIDA="$(PATH="$FALSOS:$PATH" INTERVALO=0 ESPERA_NODES=0 bash "$SCRIPT" "$@" 2>&1)"
  STATUS=$?
  RUNS="$(cat "$FAKE_LOG.runs" 2>/dev/null)"
}

export GH_FAKE_CONTA=123456789012 AWS_FAKE_CONTA=123456789012

# 1. conta da credencial diferente da AWS_ACCOUNT_ID da org → sai 4 sem disparar nada
AWS_FAKE_CONTA=999999999999 rodar
if [ "$STATUS" -eq 4 ] && [ -z "$RUNS" ] && grep -q 'aws-refresh' <<<"$SAIDA"; then
  ok "conta divergente: sai 4, manda rodar o aws-refresh e não dispara nenhum workflow"
else
  falha "conta divergente: sai 4, manda rodar o aws-refresh e não dispara nenhum workflow" "status=$STATUS runs=$RUNS saida=$SAIDA"
fi

# 2. AWS_ACCOUNT_ID ausente na org → também sai 4
GH_FAKE_CONTA="" rodar
if [ "$STATUS" -eq 4 ] && [ -z "$RUNS" ]; then
  ok "AWS_ACCOUNT_ID ausente: sai 4 sem disparar nada"
else
  falha "AWS_ACCOUNT_ID ausente: sai 4 sem disparar nada" "status=$STATUS runs=$RUNS"
fi

# 2b. AWS_HABILITADO desligado ou ausente → sai 6 sem disparar nada (os CDs só pulariam os jobs)
for valor in false ""; do
  GH_FAKE_HABILITADO="$valor" rodar
  if [ "$STATUS" -eq 6 ] && [ -z "$RUNS" ] && grep -q 'AWS_HABILITADO' <<<"$SAIDA"; then
    ok "AWS_HABILITADO='$valor': sai 6, explica e não dispara nenhum workflow"
  else
    falha "AWS_HABILITADO='$valor': sai 6, explica e não dispara nenhum workflow" "status=$STATUS runs=$RUNS saida=$SAIDA"
  fi
done

# 3. ordem completa dos workflows
rodar --ref develop
ESPERADO="hck-fiapx-infra-k8s cd.yml ref=develop acao=apply
hck-fiapx-infra-db cd.yml ref=develop acao=apply
hck-fiapx-infra-k8s gateway.yml ref=develop alvo=api
hck-fiapx-auth-service cd.yml ambiente=homolog
hck-fiapx-auth-service cd.yml ambiente=prod
hck-fiapx-video-service cd.yml ambiente=homolog
hck-fiapx-video-service cd.yml ambiente=prod
hck-fiapx-processor cd.yml ambiente=homolog
hck-fiapx-processor cd.yml ambiente=prod
hck-fiapx-notification-service cd.yml ambiente=homolog
hck-fiapx-notification-service cd.yml ambiente=prod
hck-fiapx-web cd.yml ambiente=homolog
hck-fiapx-web cd.yml ambiente=prod
hck-fiapx-infra-k8s gateway.yml ref=develop alvo=completo smoke=homolog,prod"
if [ "$STATUS" -eq 0 ] && [ "$RUNS" = "$ESPERADO" ]; then
  ok "dispara infra-k8s, infra-db, gateway (api), serviços por ambiente e gateway (completo) nessa ordem"
else
  falha "dispara infra-k8s, infra-db, gateway (api), serviços por ambiente e gateway (completo) nessa ordem" "status=$STATUS runs:
$RUNS
saida: $SAIDA"
fi

# 4. cada workflow é disparado na ref pedida e acompanhado até o fim
if grep -q 'gh workflow run cd.yml -R FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-web --ref develop' "$FAKE_LOG" \
  && [ "$(grep -c '^gh run watch' "$FAKE_LOG")" -eq 14 ]; then
  ok "usa --ref da opção e espera cada run (gh run watch) antes do próximo"
else
  falha "usa --ref da opção e espera cada run (gh run watch) antes do próximo" "$(grep '^gh' "$FAKE_LOG")"
fi

# 5. falha no CD do infra-k8s → para sem disparar o resto
GH_FAKE_FALHA="hck-fiapx-infra-k8s:cd.yml" rodar
if [ "$STATUS" -ne 0 ] && [ "$RUNS" = "hck-fiapx-infra-k8s cd.yml ref=main acao=apply" ]; then
  ok "falha no CD do infra-k8s: para e não dispara o resto"
else
  falha "falha no CD do infra-k8s: para e não dispara o resto" "status=$STATUS runs=$RUNS"
fi

# 6. --ambientes homolog → serviços só em homolog
rodar --ambientes homolog
if [ "$STATUS" -eq 0 ] && ! grep -q 'ambiente=prod' <<<"$RUNS" && [ "$(grep -c 'ambiente=homolog' <<<"$RUNS")" -eq 5 ] \
  && grep -qx 'hck-fiapx-infra-k8s gateway.yml ref=main alvo=completo smoke=homolog' <<<"$RUNS"; then
  ok "--ambientes homolog: os 5 CDs de serviço e o smoke do gateway só em homolog"
else
  falha "--ambientes homolog: os 5 CDs de serviço e o smoke do gateway só em homolog" "status=$STATUS runs=$RUNS"
fi

# 7. nenhum node Ready → reinicia as instâncias do node group e segue quando voltam
KUBECTL_FAKE_READY=0 KUBECTL_FAKE_READY_POS=2 rodar
if [ "$STATUS" -eq 0 ] && grep -q 'aws ec2 reboot-instances --region us-east-1 --instance-ids i-0aaa i-0bbb' "$FAKE_LOG" \
  && grep -q 'hck-fiapx-infra-db cd.yml' <<<"$RUNS"; then
  ok "0 nodes Ready: reboot das instâncias e segue"
else
  falha "0 nodes Ready: reboot das instâncias e segue" "status=$STATUS log=$(grep -E 'ec2|nodes' "$FAKE_LOG")"
fi

# 8. nodes não voltam nem com reboot → sai 5 antes do infra-db
KUBECTL_FAKE_READY=0 KUBECTL_FAKE_READY_POS=0 rodar
if [ "$STATUS" -eq 5 ] && ! grep -q 'hck-fiapx-infra-db' <<<"$RUNS"; then
  ok "nodes não voltam: sai 5 sem seguir"
else
  falha "nodes não voltam: sai 5 sem seguir" "status=$STATUS runs=$RUNS"
fi

# 9. workflow que ainda não existe (gateway antes de ser criado) → aviso e segue
GH_FAKE_SEM_WORKFLOW="hck-fiapx-infra-k8s:gateway.yml" rodar
if [ "$STATUS" -eq 0 ] && ! grep -q 'gateway.yml' <<<"$RUNS" && grep -q 'hck-fiapx-web cd.yml' <<<"$RUNS" && grep -qi 'gateway.yml.*não existe' <<<"$SAIDA"; then
  ok "workflow ausente: avisa, pula e segue"
else
  falha "workflow ausente: avisa, pula e segue" "status=$STATUS runs=$RUNS saida=$SAIDA"
fi

# 10. opção inválida → uso, sai 2 sem chamar nada
rodar --ambientes stage
if [ "$STATUS" -eq 2 ] && [ -z "$RUNS" ]; then
  ok "ambiente inválido: sai 2"
else
  falha "ambiente inválido: sai 2" "status=$STATUS"
fi

printf '\n%d/%d passaram\n' "$((total - falhas))" "$total"
[ "$falhas" -eq 0 ]
