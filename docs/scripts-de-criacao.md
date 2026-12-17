# Scripts de criação do banco de dados e dos recursos

Índice de tudo o que cria recursos do FIAP X: infraestrutura na AWS, bancos, tabelas
e a ordem para subir o ambiente do zero. Nenhum recurso é criado à mão no console.

Base dos links: `https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK`, branch `main`.

## Ordem

| # | O que | Onde | Cria |
|---|---|---|---|
| 0 | Credenciais do Lab | [`hck-fiapx-infra-k8s/scripts/aws-refresh.sh`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-k8s/blob/main/scripts/aws-refresh.sh) | secrets `AWS_*` e variável `AWS_ACCOUNT_ID` da organização no GitHub |
| 1 | Tudo, na ordem abaixo | [`hck-fiapx-infra-db/scripts/subir-tudo.sh`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-db/blob/main/scripts/subir-tudo.sh) | dispara e espera os CDs de cada repositório |
| 2 | Bucket do state Terraform | [`hck-fiapx-infra-k8s/scripts/garantir-bucket-state.sh`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-k8s/blob/main/scripts/garantir-bucket-state.sh) | `hck-fiapx-tfstate-<conta>` (versionado, privado, criptografado) |
| 3 | Plataforma | [`hck-fiapx-infra-k8s/*.tf`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-k8s) | VPC, EKS `hck-fiapx-eks` e nodes, ECR, bucket de vídeos, tópicos SNS, filas SQS e DLQs, namespaces, ingress-nginx, kube-prometheus-stack, KEDA, cluster-autoscaler, Mailpit, SSM de plataforma |
| 4 | Dados | [`hck-fiapx-infra-db/*.tf`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-db) | RDS PostgreSQL `hck-fiapx-db`, Redis, DynamoDB `hck-fiapx-notificacoes-<env>`, chave JWT e SSM de dados |
| 5 | Bancos e usuários | [`hck-fiapx-infra-db/sql/bootstrap.sql.tftpl`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-db/blob/main/sql/bootstrap.sql.tftpl), aplicado pelo Job de [`bootstrap.tf`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-db/blob/main/bootstrap.tf) | `fiapx_auth_<env>` e `fiapx_video_<env>`: um banco e um usuário de mesmo nome por serviço e ambiente, sem acesso aos outros |
| 6 | Borda | [`hck-fiapx-infra-k8s/gateway/`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-k8s/tree/main/gateway) | API Gateway HTTP `hck-fiapx-api-<env>`, VPC link, SSM `jwt-issuer` e `web-url` |
| 7 | Tabelas do auth | [`hck-fiapx-auth-service/prisma/migrations/`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-auth-service/tree/main/prisma/migrations) e [`db/schema.sql`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-auth-service/blob/main/db/schema.sql) | tabelas do banco `fiapx_auth_<env>` (migrations aplicadas pelo CD do serviço) |
| 8 | Tabelas do video | [`hck-fiapx-video-service/prisma/migrations/`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-video-service/tree/main/prisma/migrations) e [`db/schema.sql`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-video-service/blob/main/db/schema.sql) | tabelas do banco `fiapx_video_<env>` |
| 9 | Serviços | `k8s/` e `.github/workflows/cd.yml` de cada serviço | Deployments, Services, Ingress, HPA/ScaledObject |

O `db/schema.sql` de cada serviço é gerado das migrations (`prisma migrate diff`) e serve
para ler o modelo sem o Prisma; quem cria as tabelas são as migrations.

## Derrubar

[`hck-fiapx-infra-db/scripts/derrubar-tudo.sh`](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-infra-db/blob/main/scripts/derrubar-tudo.sh):
esvazia os buckets de vídeos e roda o `terraform destroy` do gateway, do infra-db e do
infra-k8s pelos CDs (`acao=destroy`). O bucket de state fica.

## Local

Para desenvolver, cada serviço sobe as dependências com `docker-compose.dev.yml`
(Postgres, Redis, MiniStack, Mailpit) e cria filas, tópicos e bucket no MiniStack com
`scripts/aws-local.sh`; as migrations rodam com `npx prisma migrate deploy`.
