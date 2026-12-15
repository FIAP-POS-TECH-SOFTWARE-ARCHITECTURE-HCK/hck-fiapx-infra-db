# hck-fiapx-infra-db

Terraform dos dados do FIAP X, na mesma VPC do `hck-fiapx-infra-k8s`, e os scripts
que sobem e derrubam o ambiente inteiro.

| Arquivo | Cria |
|---|---|
| `rds.tf` | RDS PostgreSQL 17 `hck-fiapx-db` (`db.t3.micro`, 20 GB gp3, privado: a 5432 só aceita o security group dos nodes do EKS) |
| `bootstrap.tf`, `sql/bootstrap.sql.tftpl` | Job `hck-fiapx-db-bootstrap-<hash>` no namespace `plataforma` que cria os bancos `fiapx_{auth,video}_{homolog,prod}`, cada um com usuário de mesmo nome, dono do próprio banco e sem acesso aos outros |
| `redis.tf` | Redis do cache da listagem: no cluster (`redis_modo = "cluster"`, padrão) ou ElastiCache `hck-fiapx-redis` (`redis_modo = "elasticache"`) |
| `dynamodb.tf` | tabela `hck-fiapx-notificacoes-<env>` (on-demand, `pk`/`sk`, TTL em `expiraEm`) |
| `jwt.tf` | chave RSA 2048 de cada ambiente para o auth-service |
| `ssm.tf` e os acima | parâmetros que os CDs dos serviços leem |

Índice de todos os scripts de criação (infra, SQL, migrations): [docs/scripts-de-criacao.md](docs/scripts-de-criacao.md).

## Parâmetros SSM

| Parâmetro | Tipo |
|---|---|
| `/fiapx/<env>/auth/database-url`, `/fiapx/<env>/video/database-url` | SecureString (`postgresql://<usuario>:<senha>@<host>:5432/<banco>?schema=public&sslmode=require`) |
| `/fiapx/<env>/redis-url` | String (`redis://hck-fiapx-redis:6379` no cluster; `redis://<node>:6379/0` em homolog e `/1` em prod no ElastiCache) |
| `/fiapx/<env>/dynamodb-notificacoes` | String |
| `/fiapx/<env>/jwt-private-key` | SecureString (PEM PKCS8) |

As senhas vêm de `random_password` (32 caracteres, só `-` e `_` como especiais, para não
quebrar a URL) e a chave JWT de `tls_private_key`. As duas ficam no state, que está num
bucket privado, criptografado e versionado: risco aceito para não haver passo manual a
cada conta nova do Lab.

## Dependências e ordem

Lê do state do `hck-fiapx-infra-k8s` (`fiapx/infra-k8s.tfstate`, mesmo bucket
`hck-fiapx-tfstate-<conta>`) os outputs `cluster_name`, `vpc_id`, `public_subnet_ids` e
`cluster_security_group_id`. Por isso roda **depois** do infra-k8s e **antes** dos serviços.

## Subir e derrubar tudo

```bash
scripts/subir-tudo.sh [--ref develop|main] [--ambientes homolog,prod]
scripts/derrubar-tudo.sh [--ref develop|main]
```

Precisam de `gh` autenticado com acesso à organização, `aws` com a credencial do Lab e
`kubectl`. Os dois conferem antes se a conta da credencial é a da variável
`AWS_ACCOUNT_ID` da org; se não for, saem com 4 e pedem para rodar o `aws-refresh`.

O `subir-tudo.sh` dispara e espera, nesta ordem: CD do infra-k8s; confere nodes `Ready`
(reinicia as instâncias se nenhum voltar em 5 min); CD do infra-db; gateway só com a
API e os SSM (`alvo=api`); CDs de auth, video, processor, notification e web em cada
ambiente; gateway completo (`alvo=completo`). No fim, imprime as URLs. Workflow que ainda
não existe num repositório é pulado com aviso.

O `derrubar-tudo.sh` pede para digitar o número da conta, esvazia os buckets
`hck-fiapx-videos-*` e roda o destroy do gateway, do infra-db e do infra-k8s pelos CDs
(`acao=destroy`).

Contrato dos workflows disparados: `cd.yml` dos repositórios de infra com inputs `ref` e
`acao`; `gateway.yml` do infra-k8s com `ref`, `alvo` (`api`/`completo`) e `acao`;
`cd.yml` dos serviços com `ambiente`.

## CI e CD

- **CI** (PR e push na `develop`): `terraform fmt`, `validate`, `terraform test` (providers
  falsos, sem AWS), testes e shellcheck dos scripts. `plan` só com `AWS_HABILITADO`.
- **CD** (push na `main` ou `workflow_dispatch` com `ref` e `acao`): só com
  `AWS_HABILITADO`. Calcula o bucket de state pela conta, aplica (ou destrói) e, no apply,
  roda `test/verificar-isolamento.sh homolog`.

## Testes

| Comando | Confere |
|---|---|
| `terraform init -backend=false && terraform test` | nomes do contrato, rede do RDS e do Redis, SQL do bootstrap, SSM (sem AWS) |
| `bash scripts/test/<nome>.test.sh` | scripts com `aws`, `gh` e `kubectl` falsos |
| `bash test/verificar-isolamento.sh homolog` | com o ambiente no ar: cada serviço entra no próprio banco e leva `permission denied for database` no do outro |

## Custo aproximado (us-east-1)

| Recurso | US$/h |
|---|---|
| RDS `db.t3.micro` + 20 GB gp3 | ~0,02 |
| ElastiCache `cache.t3.micro` (só no modo `elasticache`) | ~0,02 |
| DynamoDB on-demand, SSM Standard | ~0 parado |
