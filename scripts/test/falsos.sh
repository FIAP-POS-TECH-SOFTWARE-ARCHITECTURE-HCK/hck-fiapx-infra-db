#!/usr/bin/env bash
# Executáveis falsos de gh, aws e kubectl para os testes do subir-tudo e do
# derrubar-tudo. Uso: source falsos.sh; criar_falsos <dir>
#
# Variáveis que controlam os falsos:
#   GH_FAKE_CONTA            valor de `gh variable get AWS_ACCOUNT_ID` (vazio = variável ausente)
#   GH_FAKE_HABILITADO       valor de `gh variable get AWS_HABILITADO` (padrão true; vazio = variável ausente)
#   GH_FAKE_FALHA            "<repo>:<workflow>" cujo run termina com falha no `gh run watch`
#   GH_FAKE_SEM_WORKFLOW     "<repo>:<workflow>" que ainda não existe (`gh workflow view` falha)
#   AWS_FAKE_CONTA           conta devolvida pelo sts
#   KUBECTL_FAKE_READY       nodes Ready antes de um reboot
#   KUBECTL_FAKE_READY_POS   nodes Ready depois do reboot (padrão = KUBECTL_FAKE_READY)
#   AWS_FAKE_BUCKETS         buckets devolvidos pelo list-buckets (separados por espaço)
# Todas as chamadas vão para $FAKE_LOG; os `gh workflow run`, também para $FAKE_LOG.runs.

criar_falsos() {
  local dir="$1"
  cat > "$dir/gh" <<'FALSO'
#!/usr/bin/env bash
echo "gh $*" >> "$FAKE_LOG"
repo=""
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  [ "${args[$i]}" = "-R" ] && repo="${args[$((i + 1))]##*/}"
done
case "$1 $2" in
  "variable get")
    if [ "$3" = "AWS_HABILITADO" ]; then
      [ -n "${GH_FAKE_HABILITADO-true}" ] || { echo "variable AWS_HABILITADO was not found" >&2; exit 1; }
      printf '%s\n' "${GH_FAKE_HABILITADO-true}"
      exit 0
    fi
    [ -n "${GH_FAKE_CONTA:-}" ] || { echo "variable AWS_ACCOUNT_ID was not found" >&2; exit 1; }
    printf '%s\n' "$GH_FAKE_CONTA" ;;
  "workflow view")
    [ "$repo:$3" = "${GH_FAKE_SEM_WORKFLOW:-}" ] && { echo "could not find any workflows named $3" >&2; exit 1; }
    exit 0 ;;
  "workflow run")
    n=$(($(wc -l < "$FAKE_LOG.ids" 2>/dev/null || echo 0) + 1))
    echo "$n $repo $3" >> "$FAKE_LOG.ids"
    extras=""
    for ((i = 3; i < ${#args[@]}; i++)); do
      [ "${args[$i]}" = "-f" ] && extras="$extras ${args[$((i + 1))]}"
    done
    echo "$repo $3$extras" >> "$FAKE_LOG.runs" ;;
  "run list")
    wf=""
    for ((i = 0; i < ${#args[@]}; i++)); do
      [ "${args[$i]}" = "--workflow" ] && wf="${args[$((i + 1))]}"
    done
    # mais novo primeiro, como o gh
    awk -v r="$repo" -v w="$wf" '$2 == r && $3 == w { print $1 }' "$FAKE_LOG.ids" 2>/dev/null | sort -rn ;;
  "run watch")
    linha="$(awk -v id="$3" '$1 == id' "$FAKE_LOG.ids")"
    set -- $linha
    [ "$2:$3" = "${GH_FAKE_FALHA:-}" ] && { echo "run $1 failed"; exit 1; }
    exit 0 ;;
  *) echo "gh falso: chamada inesperada: gh $*" >&2; exit 99 ;;
esac
FALSO
  cat > "$dir/aws" <<'FALSO'
#!/usr/bin/env bash
echo "aws $*" >> "$FAKE_LOG"
case "$1 $2" in
  "sts get-caller-identity") printf '%s\n' "${AWS_FAKE_CONTA:-123456789012}" ;;
  "eks update-kubeconfig") exit 0 ;;
  "ec2 describe-instances") printf 'i-0aaa\ti-0bbb\n' ;;
  "ec2 reboot-instances") touch "$FAKE_LOG.reboot" ;;
  "ssm get-parameter") echo "ParameterNotFound" >&2; exit 254 ;;
  "s3api list-buckets") printf '%s\n' "${AWS_FAKE_BUCKETS:-}" ;;
  "s3 rm") exit 0 ;;
  *) echo "aws falso: chamada inesperada: aws $*" >&2; exit 99 ;;
esac
FALSO
  cat > "$dir/kubectl" <<'FALSO'
#!/usr/bin/env bash
echo "kubectl $*" >> "$FAKE_LOG"
if [ "$1 $2" = "get nodes" ]; then
  prontos="${KUBECTL_FAKE_READY:-2}"
  [ -f "$FAKE_LOG.reboot" ] && prontos="${KUBECTL_FAKE_READY_POS:-$prontos}"
  for ((i = 1; i <= 2; i++)); do
    if [ "$i" -le "$prontos" ]; then echo "no-$i Ready <none> 1d v1.35"; else echo "no-$i NotReady <none> 1d v1.35"; fi
  done
  exit 0
fi
echo "kubectl falso: chamada inesperada: kubectl $*" >&2
exit 99
FALSO
  chmod +x "$dir/gh" "$dir/aws" "$dir/kubectl"
}
