#!/usr/bin/env bash
# Funções do subir-tudo.sh e do derrubar-tudo.sh (carregar com source).
#
# Variáveis:
#   HCK_ORG       organização do GitHub (padrão FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK)
#   INTERVALO     segundos entre consultas (padrão 15)
#   ESPERA_NODES  segundos esperando um node Ready, antes e depois do reboot (padrão 300)

ORG="${HCK_ORG:-FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK}"
REGIAO="${AWS_REGION:-us-east-1}"
CLUSTER="hck-fiapx-eks"
INTERVALO="${INTERVALO:-15}"
ESPERA_NODES="${ESPERA_NODES:-300}"

info() { printf '==> %s\n' "$*"; }
aviso() { printf 'aviso: %s\n' "$*" >&2; }
erro() { printf 'erro: %s\n' "$*" >&2; }

# Conta da credencial atual (sts), sem \r do aws do Windows.
conta_da_credencial() {
  aws sts get-caller-identity --query Account --output text 2>/dev/null | tr -d '\r\n'
}

# Sai 4 se a credencial não for da conta gravada em AWS_ACCOUNT_ID na org: os CDs
# rodariam com os secrets de outra sessão (ou expirados). Imprime a conta se ok.
conferir_conta() {
  local conta esperada
  conta="$(conta_da_credencial)" || true
  esperada="$(gh variable get AWS_ACCOUNT_ID --org "$ORG" 2>/dev/null | tr -d '\r[:space:]')" || true
  if [ -z "$conta" ]; then
    erro "não consegui ler a conta pelo sts (credencial ausente ou expirada): rode o aws-refresh"
    exit 4
  fi
  if [ "$conta" != "$esperada" ]; then
    erro "a credencial é da conta $conta, mas a variável AWS_ACCOUNT_ID da org é '${esperada:-<ausente>}'."
    erro "Os secrets da org estão desatualizados: rode o aws-refresh (hck-fiapx-infra-k8s/scripts/aws-refresh.sh) e tente de novo."
    exit 4
  fi
  printf '%s' "$conta"
}

# Sai 6 se a variável AWS_HABILITADO da org não for "true": os CDs pulam os jobs que tocam
# a AWS e terminariam "verdes" sem criar (ou apagar) nada.
conferir_habilitado() {
  local valor
  valor="$(gh variable get AWS_HABILITADO --org "$ORG" 2>/dev/null | tr -d '\r[:space:]')" || true
  if [ "$valor" != "true" ]; then
    erro "a variável AWS_HABILITADO da org $ORG é '${valor:-<ausente>}': os CDs pulariam tudo o que toca a AWS."
    erro "Ligue com: gh variable set AWS_HABILITADO --org $ORG --visibility all --body true"
    exit 6
  fi
}

# Instante (UTC, ISO 8601) de alguns segundos atrás, com GNU date ou BSD date.
instante_utc() {
  local antes="$1" agora
  agora="$(date -u +%s)"
  date -u -d "@$((agora - antes))" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
    || date -u -r "$((agora - antes))" +%Y-%m-%dT%H:%M:%SZ
}

workflow_existe() {
  gh workflow view "$2" -R "$ORG/$1" >/dev/null 2>&1
}

RUNS_VISTOS=" "

# Dispara um workflow_dispatch e espera o run terminar. Falha se o run falhar.
# Uso: disparar_e_esperar <repo> <workflow> <ref> [-f chave=valor ...]
disparar_e_esperar() {
  local repo="$1" workflow="$2" ref="$3" desde id="" tentativa candidato
  shift 3
  # margem para relógio adiantado; runs já acompanhados ficam de fora
  desde="$(instante_utc 60)"
  info "$repo: $workflow (ref $ref) $*"
  gh workflow run "$workflow" -R "$ORG/$repo" --ref "$ref" "$@" >/dev/null || {
    erro "não consegui disparar $workflow em $repo"
    return 1
  }
  for tentativa in $(seq 1 20); do
    for candidato in $(gh run list -R "$ORG/$repo" --workflow "$workflow" --event workflow_dispatch --limit 20 \
      --json databaseId,createdAt --jq ".[] | select(.createdAt >= \"$desde\") | .databaseId"); do
      case "$RUNS_VISTOS" in *" $candidato "*) ;; *) id="$candidato" ;; esac
    done
    [ -n "$id" ] && break
    [ "$tentativa" -lt 20 ] && sleep "$INTERVALO"
  done
  if [ -z "$id" ]; then
    erro "o run de $workflow em $repo não apareceu"
    return 1
  fi
  RUNS_VISTOS="$RUNS_VISTOS$id "
  if ! gh run watch "$id" -R "$ORG/$repo" --exit-status --interval "${INTERVALO/#0/1}" >/dev/null; then
    erro "$workflow em $repo falhou: gh run view $id -R $ORG/$repo --log-failed"
    return 1
  fi
  info "$repo: $workflow ok (run $id)"
}

contar_nodes_ready() {
  kubectl get nodes --no-headers 2>/dev/null | awk '$2 == "Ready"' | wc -l | tr -d '[:space:]'
}

# Espera ao menos um node Ready por até ESPERA_NODES segundos. Status 1 se não houver.
esperar_nodes() {
  local fim=$((SECONDS + ESPERA_NODES)) prontos
  while true; do
    prontos="$(contar_nodes_ready)"
    if [ "${prontos:-0}" -gt 0 ]; then
      info "nodes Ready: $prontos"
      return 0
    fi
    [ "$SECONDS" -ge "$fim" ] && return 1
    sleep "$INTERVALO"
  done
}

# Nodes que voltam de um Lab desligado sem entrar no cluster: reboot das instâncias.
conferir_nodes() {
  aws eks update-kubeconfig --region "$REGIAO" --name "$CLUSTER" >/dev/null
  esperar_nodes && return 0
  local instancias
  instancias="$(aws ec2 describe-instances --region "$REGIAO" \
    --filters "Name=tag:eks:cluster-name,Values=$CLUSTER" Name=instance-state-name,Values=running \
    --query 'Reservations[].Instances[].InstanceId' --output text | tr -d '\r')"
  if [ -n "$instancias" ]; then
    aviso "nenhum node Ready em ${ESPERA_NODES}s: reiniciando as instâncias do node group"
    # shellcheck disable=SC2086 # um id por palavra
    aws ec2 reboot-instances --region "$REGIAO" --instance-ids $instancias
    esperar_nodes && return 0
  fi
  erro "nenhum node Ready em $CLUSTER (veja kubectl get nodes e o node group no console)"
  return 1
}
