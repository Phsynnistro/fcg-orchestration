# FIAP Cloud Games — Orquestração (Tech Challenge Fase 3)

Repositório de **infraestrutura e orquestração** da FCG e **guia central da entrega**. Ele sobe a aplicação completa
com Docker Compose ou Kubernetes (Kind), versiona o **API Gateway** e a **stack de monitoramento**, e concentra a
documentação de arquitetura e as decisões (ADRs).

> 📐 Arquitetura: [`docs/arquitetura.md`](docs/arquitetura.md) · Decisões: [`docs/adr`](docs/adr) ·
> Requisitos × implementação: [`docs/matriz-requisitos.md`](docs/matriz-requisitos.md) ·
> Conceitos do curso × código: [`docs/mapa-do-curso.md`](docs/mapa-do-curso.md) ·
> Vídeo: [`docs/roteiro-video.md`](docs/roteiro-video.md) · Relatório: [`docs/relatorio-entrega.txt`](docs/relatorio-entrega.txt)

## Fase 3 em 1 minuto

| Requisito do enunciado | Solução escolhida | Onde está | Decisão |
|---|---|---|---|
| API Gateway como única entrada, validando JWT e roteando Users e Catalog | **Kong OSS 3.9 (DB-less)** com plugin `jwt` RS256; as APIs ficam `ClusterIP` e só o `kong-proxy` é exposto | [`kong/kong.yml`](kong/kong.yml), `k8s/70-kong-*` | [ADR-0014](docs/adr/0014-api-gateway-kong-db-less.md) |
| NotificationsAPI como função serverless acionada pela fila | **Azure Functions (.NET 10 isolated) + gatilho RabbitMQ + KEDA (0 → N)**, IaC em **Terraform** | repositório [fcg-notifications-function](https://github.com/Phsynnistro/fcg-notifications-function) | [ADR-0015](docs/adr/0015-notificacoes-como-funcao-serverless.md) |
| Observabilidade (escolher A ou B) | **Opção A — Prometheus + Grafana**, implantados por manifestos K8s; Users e Catalog expõem `/metrics` (OpenTelemetry). Logs de todos os pods (inclusive da função) no **Loki**, coletados pelo **Grafana Alloy** e consultados no mesmo Grafana; traces no Jaeger | `k8s/60-prometheus-*`, `k8s/61-grafana-*`, `k8s/62-loki-*`, `k8s/63-alloy-*`, `monitoring/` | [ADR-0016](docs/adr/0016-metricas-com-prometheus-e-grafana.md), [ADR-0019](docs/adr/0019-logs-centralizados-com-loki-e-alloy.md) |
| NoSQL com driver oficial | **MongoDB** (`MongoDB.Driver`) para as **avaliações de jogos** do CatalogAPI | `fcg-catalog-api`, `k8s/30-catalog-api-07-mongodb.yaml` | [ADR-0017](docs/adr/0017-mongodb-para-avaliacoes-de-jogos.md) |
| Cache distribuído | **Redis** via `IDistributedCache` (StackExchange.Redis), cache-aside no catálogo e no resumo de avaliações | `fcg-catalog-api`, `k8s/30-catalog-api-08-redis.yaml` | [ADR-0018](docs/adr/0018-cache-distribuido-com-redis.md) |

**Subir tudo no Kubernetes (caminho da demonstração), na ordem:**

```bash
kind create cluster --name fcg --config cluster/kind-config.yaml   # 1. cluster (mapeia o gateway em localhost:8000)
./scripts/k8s-deploy.sh                                            # 2. build + load das imagens + kubectl apply -f k8s/
cd ../fcg-notifications-function && TF_VAR_rabbitmq_password=fcg_dev_pwd ./scripts/deploy-kind.sh && cd -   # 3. KEDA + função (Terraform)
./scripts/gateway-smoke.sh                                         # 4. prova o gateway: roteamento, 401, 429
USERS_URL=http://localhost:8000 CATALOG_URL=http://localhost:8000 PAYMENTS_URL=http://localhost:8000 \
  ./scripts/e2e-flow.sh                                            # 5. cadastro + compra PELO gateway (aciona a função)
./scripts/k8s-port-forward.sh                                      # 6. Grafana :3000 (admin / fcg_dev_pwd), Prometheus :9090, Jaeger :16686
```

> **Máquina:** o ambiente completo (3 APIs × 2 réplicas, 3 PostgreSQL, MongoDB, Redis, RabbitMQ, Kong, Jaeger,
> Prometheus, Grafana, Loki, Alloy e o KEDA) precisa de **~10 GB livres para o Docker**. Em um PC de 8 GB o control-plane do Kind
> reinicia em loop (testado). Nesse caso, reduza as APIs a 1 réplica (`kubectl -n fcg patch hpa <api> -p '{"spec":{"minReplicas":1}}'`)
> e feche os demais programas antes de gravar.

As seções abaixo detalham cada peça: Docker Compose (§1), fluxos (§2), Kubernetes (§3), **API Gateway**,
**observabilidade, MongoDB e Redis**, e onde editar os manifestos (§4).

## Os 5 repositórios

| Repositório | Papel | Porta local |
|---|---|---|
| **fcg-orchestration** (este) | docker-compose, ambiente Kubernetes completo, scripts, documentação | — |
| [fcg-users-api](https://github.com/Phsynnistro/fcg-users-api) | Cadastro, login (JWT RS256), autorização · publica `UserCreatedEvent` | 5001 |
| [fcg-catalog-api](https://github.com/Phsynnistro/fcg-catalog-api) | CRUD de jogos, compra, biblioteca · publica `OrderPlacedEvent`, consome `PaymentProcessedEvent` | 5002 |
| [fcg-payments-api](https://github.com/Phsynnistro/fcg-payments-api) | Pagamento simulado · consome `OrderPlacedEvent`, publica `PaymentProcessedEvent` | 5003 |
| [fcg-notifications-function](https://github.com/Phsynnistro/fcg-notifications-function) | **Função serverless** (Azure Functions + KEDA, escala 0→N) · e-mails simulados a partir de `UserCreatedEvent` e `PaymentProcessedEvent` · [ADR-0015](docs/adr/0015-notificacoes-como-funcao-serverless.md) | 5004 (compose) |

**Os repositórios precisam estar lado a lado** (o compose e os scripts usam caminhos relativos):

```
fcg/
├── fcg-orchestration/        ← você está aqui
├── fcg-users-api/
├── fcg-catalog-api/
├── fcg-payments-api/
└── fcg-notifications-function/
```

```bash
mkdir fcg && cd fcg
git clone https://github.com/Phsynnistro/fcg-orchestration.git
GITHUB_OWNER=Phsynnistro ./fcg-orchestration/scripts/clone-repos.sh
```

## Pré-requisitos

| Ferramenta | Para quê |
|---|---|
| Docker Desktop (ou Docker Engine + Compose v2) | containers e build das imagens |
| Um cluster local: **Kind**, Minikube ou Kubernetes do Docker Desktop | deploy K8s |
| `kubectl` | aplicar manifestos |
| `curl` + `jq` (bash) **ou** PowerShell 7 (Windows) | scripts de teste ponta a ponta |
| .NET SDK 10 (opcional) | rodar/depurar um serviço com `dotnet run` |

No Windows, rode os `.sh` pelo **Git Bash/WSL** ou use as versões `.ps1` com `pwsh`.

## 1. Executar com Docker Compose

```bash
cd fcg-orchestration
docker compose up -d --build      # ou: docker-compose up -d --build
docker compose ps                 # aguarde todos "running"/"healthy"
```

Não é preciso `.env`: o compose traz defaults de **desenvolvimento**. Para sobrescrever algum valor,
`cp .env.example .env` e edite.

| O quê | Endereço |
|---|---|
| UsersAPI (Scalar/OpenAPI) | http://localhost:5001/scalar |
| CatalogAPI | http://localhost:5002/scalar |
| PaymentsAPI | http://localhost:5003/scalar |
| Função de notificações (host) | http://localhost:5004/ |
| RabbitMQ Management | http://localhost:15672 (`fcg` / `fcg_dev_pwd`) |
| **Jaeger (traces)** | http://localhost:16686 |
| **Grafana (métricas — Fase 3)** | http://localhost:3000 (`admin` / `fcg_dev_pwd`) → dashboard **FCG • APIs** |
| Prometheus | http://localhost:9090 (Status › Targets: `users-api` e `catalog-api` UP) |
| MongoDB do Catalog | `mongodb://fcg_catalog:catalog_mongo_dev_pwd@localhost:27017/fcg_catalog` (Compass/mongosh) |
| Redis do Catalog | `localhost:6379`, senha `catalog_redis_dev_pwd` |

Encerrar: `docker compose down` · Zerar os dados: `docker compose down -v`

## 2. Testar os fluxos

```bash
./scripts/e2e-flow.sh             # bash (curl + jq)
pwsh ./scripts/e2e-flow.ps1       # Windows / PowerShell 7
```

O script executa e valida: **(A)** cadastro → e-mail de boas-vindas; **(B)** compra aprovada → biblioteca + e-mail;
**(C)** compra recusada (jogo acima do limite simulado de R$ 300); **(D)** compra duplicada (409) e autorização por
papel (403 para usuário comum, 201 para Admin). Para demonstração manual: [`requests/fcg.http`](requests/fcg.http).

- E-mails simulados: `docker compose logs -f notifications-function`
- Trace da compra: Jaeger → Service `catalog-api` → Operation `POST /api/orders`
- Administrador criado no startup: `admin@fcg.local` / `Admin@12345`

## 3. Deploy no Kubernetes local

### 3.1 Criar o cluster (escolha um)

```bash
kind create cluster --config cluster/kind-config.yaml     # Kind → contexto kind-fcg
minikube start --memory=6g --cpus=4                       # Minikube
# Docker Desktop → Settings › Kubernetes › Enable Kubernetes
```

### 3.2 Imagens no cluster

O cluster local precisa enxergar as imagens `fcg/*:1.0.0`:

```bash
for s in users catalog payments; do docker build -t fcg/$s-api:1.0.0 ../fcg-$s-api; done
# Kind:     for s in users catalog payments; do kind load docker-image fcg/$s-api:1.0.0 --name fcg; done
# Minikube: for s in users catalog payments; do minikube image load fcg/$s-api:1.0.0; done
# Docker Desktop: nada a fazer (mesmo daemon Docker)
```

### 3.3 Deploy — o comando do desafio

```bash
cd k8s
kubectl apply -f .
kubectl -n fcg get pods
```

A pasta `k8s/` contém o **ambiente completo** (padrão "repositório de ambiente", [ADR-0013](docs/adr/0013-repositorio-de-ambiente.md)).
O prefixo numérico define a ordem de aplicação:

| Prefixo | Conteúdo |
|---|---|
| `00` | Namespace `fcg` |
| `10–14` | RabbitMQ: ConfigMap (arquivo de conf), Secret, PVC, Deployment, Service |
| `15–16` | Jaeger: Deployment, Service |
| `70` | API Gateway Kong: ConfigMaps (processo e `kong.yml`), Deployment, Service NodePort, HPA |
| `20`/`30`/`40` | Users / Catalog / Payments: ConfigMap, Secrets, banco (PVC + Deployment + Service), Deployment, Service, HPA |
| `30-…-07` / `30-…-08` | Fase 3 — MongoDB (init do usuário de aplicação, PVC, Deployment, Service) e Redis do Catalog |
| `60` | Fase 3 — Prometheus: RBAC de descoberta, ConfigMap (scrape por anotações), Deployment, Service |
| `61` | Fase 3 — Grafana: Secret do admin, provisionamento e dashboard (ConfigMaps gerados), Deployment, Service |
| `62`/`63` | Fase 3 — Logs: Loki (ConfigMap gerado, Deployment, Service) e Grafana Alloy (RBAC de leitura de `pods/log`, ConfigMap gerado, Deployment) |

Resultado esperado: 3 APIs × 2 réplicas (mínimo do HPA), 3 PostgreSQL, MongoDB, Redis, RabbitMQ, Jaeger,
Prometheus, Grafana, Loki e Alloy — todos `Running`.

Atalho que faz build, carga das imagens, apply e espera os rollouts: `./scripts/k8s-deploy.sh` (ou `pwsh ./scripts/k8s-deploy.ps1`).

**Notificações (Fase 3):** não estão em `k8s/`. A função tem repositório e Terraform próprios (requisito do desafio):
instala o KEDA, declara as filas `notifications-fn.*` com DLQ e cria o Deployment com **0 réplicas**, que o KEDA
escala conforme o tamanho das filas ([ADR-0015](docs/adr/0015-notificacoes-como-funcao-serverless.md)).

```bash
cd ../fcg-notifications-function && TF_VAR_rabbitmq_password=fcg_dev_pwd ./scripts/deploy-kind.sh
```

### 3.4 Acessar e testar no cluster

```bash
./scripts/k8s-port-forward.sh      # mesmas portas do compose (5001–5003, 15672, 16686, 9090, 3000)
./scripts/e2e-flow.sh              # em outro terminal
kubectl -n fcg logs -l app.kubernetes.io/name=notifications-function --tail=80   # vazio se a função estiver em 0 réplicas
```

### 3.5 HPA com métricas reais (opcional)

```bash
./scripts/k8s-install-metrics-server.sh
kubectl -n fcg get hpa             # TARGETS passa de <unknown> para a % de CPU
```

Remover tudo (inclusive volumes): `./scripts/k8s-destroy.sh`

## 3A. API Gateway (Kong) — Fase 3

A partir da Fase 3, **o Kong é a única porta de entrada** da FCG: as APIs continuam `ClusterIP` (invisíveis fora do
cluster) e todo cliente fala com `http://localhost:8000`. Decisões e alternativas: [ADR-0014](docs/adr/0014-api-gateway-kong-db-less.md).

| O quê | Onde |
|---|---|
| Rotas, plugins e consumer (fonte da verdade) | [`kong/kong.yml`](kong/kong.yml) |
| Manifestos (ConfigMaps, Deployment, Service NodePort 30080, HPA) | `k8s/70-kong-*` |
| Gerar o ConfigMap a partir do `kong.yml` / validar no CI | `./scripts/kong-sync-config.sh` / `--check` |
| Demonstração (roteamento, 401, token forjado, 429) | `./scripts/gateway-smoke.sh` |

**Como acessar o gateway:**

| Cluster | URL |
|---|---|
| Kind (criado com `cluster/kind-config.yaml`) | http://localhost:8000 |
| Docker Desktop | http://localhost:30080 (ou `GATEWAY_URL=http://localhost:30080` nos scripts) |
| Minikube | `minikube service kong-proxy -n fcg --url` |
| Qualquer um | `./scripts/k8s-port-forward.sh` → http://localhost:8000 |

> Cluster Kind criado **antes** desta versão não tem o mapeamento da porta 8000: recrie
> (`kind delete cluster --name fcg` e seção 3.1) ou use o port-forward.

```bash
./scripts/gateway-smoke.sh                                    # prova os requisitos do gateway
USERS_URL=http://localhost:8000 CATALOG_URL=http://localhost:8000 PAYMENTS_URL=http://localhost:8000 \
  ./scripts/e2e-flow.sh                                       # fluxo de negócio completo PELO gateway
kubectl -n fcg port-forward deploy/kong 8001:8001 &           # Admin API (somente leitura em DB-less)
curl -s localhost:8001/routes | jq '.data[] | {name, methods, paths}'
```

| Rota pública (sem token) | Rota protegida (JWT RS256 validado no Kong) |
|---|---|
| `POST /api/auth/login`, `POST /api/users`, `GET /api/games[/{id}]` | `GET /api/users/**`, `POST/PUT/DELETE /api/games/**`, `/api/orders/**`, `/api/library`, `GET /api/payments/**` |

O gateway **autentica** (assinatura, `iss`, `exp`, `nbf`); as APIs continuam validando o token e fazem a
**autorização** (papel Admin, dono do pedido). `/health`, `/scalar` e `/.well-known/*` não são expostos.

**Alterar uma rota:** edite `kong/kong.yml` → `./scripts/kong-sync-config.sh` → `cd k8s && kubectl apply -f .`
(o hash da configuração no Deployment muda e o Kong faz rolling update sozinho).
**Rotacionar a chave JWT:** `./scripts/generate-jwt-keys.sh` → Secret do UsersAPI → cole a pública que o
`kong-sync-config.sh --check` mostrar em `kong/kong.yml` → rode o script sem `--check`.
## Fase 3 — Observabilidade (Opção A), MongoDB e Redis

### Stack de observabilidade escolhida: **Opção A — Prometheus + Grafana**

| Peça | Onde | Por quê |
|---|---|---|
| Instrumentação | `Infrastructure/Observability/ObservabilityExtensions.cs` (Users e Catalog) | SDK do **OpenTelemetry** (já usado para traces) com o **exporter Prometheus** em `GET /metrics`. Uma API de instrumentação só; trocar de backend = trocar o exporter |
| Métrica-base | `http.server.request.duration` (nativa do ASP.NET Core) | um histograma responde latência (percentis), contagem (total e por status code) e taxa de erro |
| Coleta | Prometheus — `k8s/60-prometheus-*` | descobre os **pods** pelas anotações `prometheus.io/*` (cada réplica do HPA é uma série); RBAC mínimo no namespace |
| Visualização | Grafana — `k8s/61-grafana-*`, `monitoring/grafana/` | datasource e dashboard **provisionados como código** (mesmo JSON no compose e no K8s) |

Decisão completa e alternativas (Datadog/New Relic, prometheus-net, Operator): [ADR-0016](docs/adr/0016-metricas-com-prometheus-e-grafana.md).

**Dashboard "FCG • APIs (Users e Catalog)"** — filtro por serviço, atualização a cada 5 s:
requisições/s por serviço e por status code, total por status code no período, taxa de erro 4xx e 5xx,
latência p50/p95/p99 por serviço, p95 por rota e hit ratio do cache Redis.

```bash
./scripts/generate-traffic.sh                 # 2 min de tráfego variado (200, 404, 401) para o dashboard
docker compose stop catalog-db; sleep 20; docker compose start catalog-db   # opcional: ver 5xx no painel de erros
```

Consultas PromQL usadas (para explicar no vídeo):

```promql
# Throughput
sum by (service) (rate(http_server_request_duration_seconds_count[1m]))
# Taxa de erro 5xx
sum by (service) (rate(http_server_request_duration_seconds_count{http_response_status_code=~"5.."}[1m]))
  / sum by (service) (rate(http_server_request_duration_seconds_count[1m]))
# Latência p95
histogram_quantile(0.95, sum by (le, service) (rate(http_server_request_duration_seconds_bucket[1m])))
```

> Alterou o dashboard ou o provisionamento em `monitoring/grafana/`? Rode `./scripts/monitoring-sync-dashboards.sh`
> para regenerar os ConfigMaps (o CI roda `--check`).

### Logs centralizados: Loki + Grafana Alloy

O terceiro pilar, ao lado das métricas (Prometheus) e dos traces (Jaeger). O **Alloy** lê o stdout de todos os pods
do namespace `fcg` pela API do Kubernetes e envia ao **Loki**; o Grafana consulta os dois. Assim os logs da
**função serverless** continuam pesquisáveis mesmo depois que o KEDA volta a zero réplicas e os pods somem.
Decisão: [ADR-0019](docs/adr/0019-logs-centralizados-com-loki-e-alloy.md).

Grafana → **Explore** → datasource **Loki**:

```logql
{app="notifications-function"}                                  # tudo o que a função escreveu
{app="notifications-function"} |~ "E-MAIL ENVIADO|Para:|Assunto:" # só os e-mails simulados
{app=~"users-api|catalog-api"} |~ "^(fail|crit):"              # erros das APIs (formato simple do console)
sum by (app) (count_over_time({namespace="fcg"}[1m]))           # volume de log por serviço
```

### Persistência poliglota no CatalogAPI

| Dado | Banco | Por quê |
|---|---|---|
| Jogos, pedidos, biblioteca, outbox/inbox | **PostgreSQL** | invariantes transacionais (compra + evento na mesma transação) |
| **Avaliações de jogos** (nota, comentário, tags, horas jogadas) | **MongoDB** (`MongoDB.Driver` oficial) | documento lido/gravado inteiro, campos opcionais, alto volume, agregação de notas no servidor — [ADR-0017](docs/adr/0017-mongodb-para-avaliacoes-de-jogos.md) |
| Jogo por id, páginas do catálogo, resumo das avaliações | **Redis** (`IDistributedCache` + StackExchange.Redis) | cache-aside compartilhado entre réplicas, com TTL e invalidação na escrita — [ADR-0018](docs/adr/0018-cache-distribuido-com-redis.md) |

Novos endpoints do Catalog (o dono da avaliação vem do token, nunca da URL):

| Método | Rota | Acesso |
|---|---|---|
| `GET` | `/api/games/{gameId}/reviews?page=&pageSize=` | anônimo |
| `GET` | `/api/games/{gameId}/reviews/summary` | anônimo (cache Redis) |
| `PUT` | `/api/games/{gameId}/reviews/me` | autenticado **e** com o jogo na biblioteca (201 cria, 200 substitui) |
| `DELETE` | `/api/games/{gameId}/reviews/me` | autenticado |

Ver por dentro:

```bash
docker compose exec catalog-redis redis-cli --scan --pattern 'fcg:catalog:*'          # chaves do cache
docker compose exec catalog-mongo mongosh -u fcg_catalog -p catalog_mongo_dev_pwd \
  --authenticationDatabase fcg_catalog fcg_catalog --eval 'db.game_reviews.find().limit(3)'
curl -s localhost:5002/health | jq                                                   # database, mongodb, redis, bus
```

**Degradação controlada (bom para a demo):** com o Redis parado (`docker compose stop catalog-redis`) o Catalog
continua respondendo pelo banco — `/health` fica `Degraded`, `/health/ready` segue OK e o painel de cache mostra
`error`. Com o Mongo parado, só as avaliações falham; catálogo e compras seguem.

## 4. Manifestos: onde editar

A **fonte da verdade** de cada serviço é o `/k8s` do **próprio repositório** (requisito do desafio). Depois de
alterar um manifesto lá, sincronize o ambiente:

```bash
./scripts/k8s-sync-manifests.sh            # copia para k8s/ com o prefixo certo
./scripts/k8s-sync-manifests.sh --check    # o CI (validate.yml) roda isto e falha se houver divergência
```

Comunicação no cluster sempre pelo **nome do Service**: `rabbitmq:5672`, `catalog-db:5432`,
`http://users-api:80/.well-known/jwks.json`, `http://jaeger:4317`.

## 5. Antes de entregar: migrations do EF Core

Os serviços aplicam `Migrate()` quando o projeto tem migrations e caem para `EnsureCreated()` quando não tem
(atalho de estudo). Gere as migrations iniciais e versione-as:

```bash
dotnet tool install --global dotnet-ef --version 10.0.13

# a partir da raiz de cada repositório (repita para catalog e payments trocando o nome)
cd ../fcg-users-api
dotnet ef migrations add InitialCreate \
  --project src/Fcg.Users.Api --startup-project src/Fcg.Users.Api \
  --output-dir Infrastructure/Persistence/Migrations
```

O `dotnet ef` executa o `Program.cs` até o `builder.Build()` em ambiente `Development`, por isso a connection string
de `appsettings.Development.json` precisa existir (ela existe).

> Bancos já criados por `EnsureCreated` não têm o histórico de migrations: depois de gerá-las, recrie os volumes
> (`docker compose down -v`; no K8s, `./scripts/k8s-destroy.sh`).

## 6. Segurança das imagens

```bash
./scripts/scan-images.sh           # Trivy: CRITICAL/HIGH com correção disponível
```

O mesmo scan roda no CI de cada serviço e falha o pipeline se encontrar algo corrigível.

## 7. Problemas comuns

| Sintoma | Causa provável | Solução |
|---|---|---|
| `ErrImagePull` / `ImagePullBackOff` | imagem não carregada no cluster | seção 3.2 (`kind load` / `minikube image load`) |
| Pod de API em `CrashLoopBackOff` | banco ainda subindo ou Secret errado | `kubectl -n fcg logs deploy/<svc>`; a API tenta 10× antes de desistir |
| `namespaces "fcg" not found` ao aplicar um repositório isolado | — | cada `/k8s` de serviço já traz `00-namespace.yaml`; aplique a pasta inteira (`kubectl apply -f .`) |
| 401 nas primeiras chamadas ao Catalog/Payments | UsersAPI ainda não estava Ready para entregar o JWKS | aguarde; o log mostra `Token rejeitado: <motivo>` |
| Dashboard do Grafana vazio | nenhum tráfego ainda, ou alvo DOWN no Prometheus | `./scripts/generate-traffic.sh`; confira http://localhost:9090/targets |
| Catalog `/health` = `Degraded` | Redis ou MongoDB fora | esperado: o serviço degrada (ADR-0017/0018); veja `docker compose ps` |
| Nenhum trace no Jaeger | serviço sem `OTEL_EXPORTER_OTLP_ENDPOINT` ou Jaeger sem `JAEGER_LISTEN_HOST=0.0.0.0` | confira ConfigMap/compose (ADR-0011) |
| 429 Too Many Requests no login | rate limit (20/min por IP) | aguarde a janela ou ajuste `RateLimiting__Authentication__*` |
| `bad interpreter: /bin/bash^M` | script com CRLF (Windows) | o `.gitattributes` já força LF; reclone ou `git add --renormalize .` |
| 401 em todas as rotas protegidas do gateway, mas a API direta aceita o token | chave pública do `kong/kong.yml` diferente da privada do UsersAPI | `./scripts/kong-sync-config.sh --check` mostra a chave correta |
| `curl localhost:8000` recusado no Kind | cluster criado sem o `extraPortMappings` | recrie o cluster ou `./scripts/k8s-port-forward.sh` |
| `kubectl get hpa` mostra `<unknown>` | metrics-server ausente | seção 3.5 (o mínimo de 2 réplicas vale mesmo assim) |

## 8. Estrutura deste repositório

```
fcg-orchestration/
├── docker-compose.yml        ambiente completo (3 APIs + função de notificações + RabbitMQ + 3 PostgreSQL + MongoDB + Redis + Jaeger + Prometheus + Grafana)
├── .env.example              sobrescritas opcionais (o compose já tem defaults)
├── rabbitmq/20-fcg.conf      configuração do broker (mesmo conteúdo do ConfigMap)
├── kong/kong.yml             configuração declarativa do API Gateway (rotas, JWT, plugins)
├── mongo/                    script de init do MongoDB do Catalog (usuário de aplicação)
├── monitoring/               Prometheus (config do compose) e Grafana (provisionamento + dashboard JSON)
├── k8s/                      AMBIENTE completo: kubectl apply -f .
├── cluster/kind-config.yaml  definição do cluster Kind
├── scripts/                  deploy, sync de manifestos, port-forward, metrics-server, e2e, Trivy, chaves
├── requests/fcg.http         requisições para VS / VS Code / Rider
├── .github/workflows/        validação do compose e da sincronia dos manifestos
└── docs/                     arquitetura, ADRs, matriz de requisitos, mapa do curso, roteiro, relatório
```
