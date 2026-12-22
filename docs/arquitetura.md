# Arquitetura do hck-fiapx-infra-db

Parte do FIAP X. A visão do sistema inteiro (containers, fluxos, ADRs) está na [visão geral da arquitetura](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-video-service/blob/main/docs/arquitetura/visao-geral.md).

## Responsabilidade

Os dados do FIAP X (RDS PostgreSQL, Redis, DynamoDB), a chave JWT de cada ambiente e os scripts que sobem e derrubam o ambiente inteiro numa conta do Lab. O índice de tudo que cria recursos está em [scripts-de-criacao.md](scripts-de-criacao.md).

## Entradas

| Origem | O quê |
| --- | --- |
| Remote state do `hck-fiapx-infra-k8s` | VPC, subnets, security group e nome do cluster |
| Credencial do Lab e variáveis da organização | conta (STS), `AWS_ACCOUNT_ID`, `AWS_HABILITADO` |

## Saídas

| Destino | O quê |
| --- | --- |
| AWS | RDS `hck-fiapx-db` (privado), DynamoDB `hck-fiapx-notificacoes-<env>`, ElastiCache opcional |
| Cluster | Job de bootstrap que cria os bancos `fiapx_{auth,video}_{homolog,prod}` e os usuários; Redis no namespace (modo padrão) |
| SSM | `/fiapx/<env>/{auth,video}/database-url`, `redis-url`, `dynamodb-notificacoes`, `jwt-private-key` |

## Decisões locais

- **Um RDS, um banco e um usuário por serviço e ambiente**, cada usuário sem acesso aos outros bancos (`test/verificar-isolamento.sh`).
- **Bootstrap por Job no cluster:** o RDS é privado, então o SQL roda de dentro da VPC.
- **Redis no cluster por padrão** (`redis_modo = "cluster"`); `elasticache` quando o Lab liberar, com bancos 0 e 1 separando os ambientes.
- **Senhas e chave JWT geradas pelo Terraform** e guardadas no state (bucket privado, criptografado e versionado): sem passo manual a cada conta nova.
- **`subir-tudo.sh` e `derrubar-tudo.sh`** orquestram os CDs de todos os repositórios, na ordem, e conferem antes se a credencial é da conta da organização.

ADRs relacionadas: [0010 PostgreSQL, Redis e DynamoDB](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-video-service/blob/main/docs/arquitetura/adr/0010-postgres-redis-e-dynamodb.md), [0015 infra sem conta fixa](https://github.com/FIAP-POS-TECH-SOFTWARE-ARCHITECTURE-HCK/hck-fiapx-video-service/blob/main/docs/arquitetura/adr/0015-infra-sem-conta-fixa.md).
