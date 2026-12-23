# Guia de execução do FIAP X

Passo a passo para quem nunca viu o projeto: subir tudo na própria máquina (sem AWS) ou numa conta do AWS Academy.
Os detalhes de cada peça estão no README de cada repositório. Este guia só junta a ordem.

## 1. Ferramentas

| Para | Precisa de |
| --- | --- |
| rodar localmente | `git`, Node 22 ou mais novo, Docker (Desktop ou Engine com `docker compose`), `ffmpeg` no `PATH` e `bash` |
| subir na AWS | o mesmo, mais o [GitHub CLI](https://cli.github.com/) (`gh`), a AWS CLI v2 e o `kubectl` |

No Windows, rode os comandos no **Git Bash**. O Terraform não precisa estar instalado: na AWS, quem aplica são os
workflows do GitHub Actions.

## 2. Clonar os repositórios lado a lado

Os scripts procuram os outros repositórios nas pastas irmãs (`../hck-fiapx-*`). Clone todos dentro da mesma pasta:

```bash
mkdir fiapx && cd fiapx
for r in .github hck-fiapx-auth-service hck-fiapx-video-service hck-fiapx-processor \
  hck-fiapx-notification-service hck-fiapx-web hck-fiapx-infra-k8s hck-fiapx-infra-db; do
  git clone "https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/$r.git"
done
```

## 3. Rodar localmente

Um script da web sobe o sistema inteiro:

- Postgres, Redis, MiniStack (no lugar de S3, SNS, SQS e DynamoDB) e Mailpit, em containers;
- as filas, os tópicos e o bucket no MiniStack;
- os 4 serviços e a web, já com build de produção.

Na primeira vez, ele instala as dependências de cada repositório, e isso leva alguns minutos.

```bash
cd hck-fiapx-web
npm run e2e:ambiente
```

A rodada termina com `tudo no ar: web em http://localhost:3000, e-mails em http://localhost:8025`. Para usar:

1. Abra <http://localhost:3000>, clique em "Cadastre-se", crie a conta e entre.
2. Em "Meus vídeos", envie um ou mais vídeos (`.mp4`, `.avi`, `.mov`, `.mkv`, `.wmv`, `.flv` ou `.webm`). Se não tiver
   nenhum à mão, `npm run e2e:fixtures` gera dois vídeos curtos e um arquivo inválido em `e2e/fixtures/`.
3. O status muda sozinho de "Na fila" para "Processando" e depois "Pronto". Com o vídeo pronto, baixe o zip com os
   frames.
4. Envie o `e2e/fixtures/texto-renomeado.mp4`, que é texto com extensão de vídeo. Ele termina em "Falhou", e o e-mail
   de aviso aparece no Mailpit, em <http://localhost:8025>.

O mesmo fluxo roda automático no navegador:

```bash
npm run e2e:fixtures
npx playwright install chromium
npm run e2e
```

Para parar tudo (processos e containers):

```bash
npm run e2e:ambiente -- --parar
```

Se algo der errado:

- **Onde olhar:** os logs de cada serviço ficam em `hck-fiapx-web/.e2e/logs/`. A mensagem de erro diz qual arquivo abrir.
- **Portas usadas:** 3000 a 3004 (web e serviços), 5432 (Postgres), 6379 (Redis), 4566 (MiniStack), 8025 e 1025
  (Mailpit). Se o Postgres ou o Redis da máquina já ocupam a porta, use `E2E_PORTA_POSTGRES=5433` ou
  `E2E_PORTA_REDIS=6380` antes do comando.
- **Rodar de novo:** pode chamar `npm run e2e:ambiente` outra vez sem parar antes; o script encerra os processos da
  rodada anterior.

Para trabalhar num serviço só (com `npm run start:dev`), veja a seção "Como rodar localmente" do README dele.

## 4. Subir na AWS

### O que é preciso ter

- **Um AWS Academy Learner Lab.** O cluster e os pods usam a role `LabRole`, que só existe no Lab (o Lab não permite
  criar roles). Numa conta AWS comum, o Terraform falha ao procurar essa role.
- **Uma organização no GitHub com os 8 repositórios.** Os workflows leem as credenciais da AWS de secrets **da
  organização**. No plano gratuito, esses secrets só chegam a repositórios públicos.
  - Se você faz parte da `FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK` como owner, use essa organização e pule para os
    passos.
  - Se não faz, crie uma organização sua e faça fork dos 8 repositórios para ela, mantendo os nomes e deixando os
    forks públicos. Depois, nos clones dos forks, troque o nome da organização nos workflows (comando com o `sed` do GNU, que é o do
    Linux e do Git Bash; no macOS, use `gsed`). Os CDs chamam os
    workflows comuns do `.github` com `secrets: inherit`, e o GitHub só repassa os secrets dentro da mesma
    organização.

    ```bash
    MINHA_ORG=minha-org
    for r in .github hck-fiapx-*; do
      grep -rl FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK "$r/.github/workflows" 2>/dev/null |
        xargs -r sed -i "s/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/$MINHA_ORG/g"
      git -C "$r" commit -qam "ci: workflows da organização $MINHA_ORG" && git -C "$r" push -q
    done
    export HCK_ORG=$MINHA_ORG   # o aws-refresh, o subir-tudo e o derrubar-tudo passam a usar a sua org
    ```

### Passos

1. **GitHub CLI com permissão na organização** (uma vez só):

   ```bash
   gh auth login
   gh auth refresh -h github.com -s admin:org
   ```

2. **Credenciais do Lab na organização** (a cada sessão do Lab, porque elas expiram): no Lab, clique em
   **Start Lab** e abra **AWS Details → AWS CLI → Show**. Depois rode o script e cole o bloco inteiro, a partir de
   `[default]`:

   ```bash
   cd hck-fiapx-infra-k8s
   ./scripts/aws-refresh.sh     # cole o bloco e termine com Ctrl+D (no PowerShell: .\scripts\aws-refresh.ps1)
   ```

   O script confere a credencial e grava `~/.aws`, os secrets e a variável `AWS_ACCOUNT_ID` da organização. Detalhes e
   códigos de saída: [Credenciais AWS](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-k8s#credenciais-aws).

3. **Ligar os passos que tocam a AWS** (uma vez só). Todos os CDs ficam atrás desta variável:

   ```bash
   gh variable set AWS_HABILITADO --org "${HCK_ORG:-FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK}" --visibility all --body true
   ```

4. **Subir tudo:**

   ```bash
   cd ../hck-fiapx-infra-db
   scripts/subir-tudo.sh                         # main: prod e homolog com o código da main
   scripts/subir-tudo.sh --ambientes homolog     # só um ambiente, para gastar menos crédito
   ```

   O script dispara os workflows pelo GitHub Actions, na ordem das dependências, e espera cada um:

   1. rede e cluster;
   2. dados;
   3. API Gateway;
   4. os 5 deploys por ambiente;
   5. o gateway completo com o smoke.

   Ele para no primeiro erro e mostra qual run falhou. Só a criação do EKS leva uns 15 minutos.
   Acompanhe em `https://github.com/<org>/<repo>/actions`.

5. **Usar:** no fim, o script mostra a URL pública de cada ambiente, que é a URL do API Gateway. Abra a do ambiente no
   navegador e siga o mesmo roteiro do passo 3 da seção local. O Grafana e o Mailpit não ficam expostos na internet:
   o script mostra os comandos `kubectl port-forward` e o da senha do Grafana. O `kubectl` já fica configurado pelo
   script.

### Depois

- **Nova sessão do Lab:** rode o `aws-refresh` de novo. Se o Lab foi desligado com o cluster de pé, os nodes podem
  voltar fora do cluster. O `aws-refresh` mostra `nodes Ready: 0` e o comando de reboot está em
  [Nenhum node Ready](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-k8s#nenhum-node-ready).
- **Deploy de uma mudança:** merge na `develop` publica em homolog e merge na `main` publica em prod, pelo CD de cada
  repositório.
- **Derrubar tudo**, para não gastar o crédito do Lab:

  ```bash
  cd hck-fiapx-infra-db
  scripts/derrubar-tudo.sh      # pede para digitar o número da conta antes de apagar
  ```

- **Custo com tudo no ar:** cerca de US$ 0,33/h (EKS, 2 nodes, NLB e RDS); a tabela está no README do
  [hck-fiapx-infra-k8s](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-k8s#custo-aproximado).

### Códigos de saída do `subir-tudo.sh` e do `derrubar-tudo.sh`

| Código | Significado | O que fazer |
| --- | --- | --- |
| 2 | opção inválida | ver o uso no topo do script |
| 3 | (`derrubar-tudo.sh`) número da conta digitado não confere | digitar a conta da credencial |
| 4 | a credencial não é da conta em `AWS_ACCOUNT_ID`, ou expirou | rodar o `aws-refresh` |
| 5 | (`subir-tudo.sh`) nenhum node `Ready` nem depois do reboot | conferir as instâncias do node group no console do Lab |
| 6 | `AWS_HABILITADO` da organização não é `true` | passo 3 |
| 1 | um workflow falhou | abrir o run indicado na saída |
