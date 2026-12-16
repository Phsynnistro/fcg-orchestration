# FIAP Cloud Games | Tech Challenge • Fase 3

Um jogador compra um jogo e, depois que o pagamento é aprovado, pode avaliá-lo. Esta entrega acompanha a compra desde o JWT validado no Kong até o resumo de notas gravado em cache. As notificações são e-mails simulados nos logs. Os pagamentos são simulados.

**Versão da entrega** · `entrega-fase3-fiap` em todos os repositórios.

[Arquitetura](docs/arquitetura.md) · [Decisões técnicas](docs/adr/) · [Matriz de requisitos](docs/matriz-requisitos.md) · [Roteiro](docs/roteiro-video.md) · [Teste de integração](.github/workflows/demonstracao.yml)

**Execução de referência** · [GitHub Actions nº 49823458856](https://github.com/Phsynnistro/fcg-orchestration/actions/runs/49823458856) · 16/12/2026. O pedido de Pixel Quest foi aprovado. O teste confirmou a troca da nota 5 pela 4 sem duplicidade e registrou a função com 0, 1 e novamente 0 réplicas. Os [dados da execução e os 78 testes unitários](docs/evidencias/) permitem conferir a demonstração.

[Validação complementar nº 49825424688](https://github.com/Phsynnistro/fcg-orchestration/actions/runs/49825424688) · Docker Compose, Kubernetes, pagamento recusado e autorização de administrador.

## 1. Como a solução funciona

```mermaid
flowchart LR
    C[Cliente] -->|HTTP 8000| K[Kong • JWT RS256]
    K --> U[UsersAPI]
    K --> A[CatalogAPI]
    K --> P[PaymentsAPI]
    U --> UD[(PostgreSQL Users)]
    A --> AD[(PostgreSQL Catalog)]
    P --> PD[(PostgreSQL Payments)]
    A --> M[(MongoDB • avaliações)]
    A --> R[(Redis • cache)]
    U -->|UserCreated| Q{{RabbitMQ}}
    A -->|OrderPlaced| Q
    Q -->|Pedido| P
    P -->|PaymentProcessed| Q
    Q -->|Resultado| A
    Q -->|Cadastro e pagamento| F[Azure Functions]
    E[KEDA] -. escala de 0 a 5 .-> F
    E -. monitora .-> Q
```

| Repositório | Responsabilidade e arquivos de interesse |
|---|---|
| [Orquestração](https://github.com/Phsynnistro/fcg-orchestration/tree/entrega-fase3-fiap) | [Rotas e políticas](kong/kong.yml), [Kubernetes](k8s/), [monitoramento](monitoring/) e testes de aceitação |
| [UsersAPI](https://github.com/Phsynnistro/fcg-users-api/tree/entrega-fase3-fiap) | Cadastro, login, emissão de JWT e publicação do evento de cadastro |
| [CatalogAPI](https://github.com/Phsynnistro/fcg-catalog-api/tree/entrega-fase3-fiap) | Catálogo, pedidos, biblioteca, avaliações e cache. A camada de aplicação usa `IGameReviewRepository` e `ICatalogCache` |
| [PaymentsAPI](https://github.com/Phsynnistro/fcg-payments-api/tree/entrega-fase3-fiap) | Consome pedidos, simula aprovação até R$ 300 e publica o resultado |
| [Notifications Function](https://github.com/Phsynnistro/fcg-notifications-function/tree/entrega-fase3-fiap) | Azure Functions .NET 10 isolated, dois gatilhos RabbitMQ, filas de falha e [Terraform](https://github.com/Phsynnistro/fcg-notifications-function/tree/entrega-fase3-fiap/infra/terraform) |

**Observabilidade escolhida • Opção A.** Prometheus e Grafana são implantados por manifestos Kubernetes e dispensam conta de APM. O OpenTelemetry expõe `/metrics` em Users e Catalog. O Prometheus descobre as réplicas anotadas e coleta as séries a cada 5 segundos. O Grafana recebe o painel e as fontes de dados por provisionamento. Alloy envia os logs ao Loki. Jaeger recebe os traces por OTLP.

## 2. Preparar o ambiente

Use Linux ou WSL com Bash, Docker em modo Linux, Git, kubectl, Kind, Terraform ≥ 1.9, Node.js 22+, curl e jq. O SDK .NET 10 só é necessário para compilar fora dos containers. Para o conjunto completo, reserve cerca de 10 GB de RAM para Docker e espaço para as imagens. Em uma máquina de 8 GB, prefira o [teste no GitHub Actions](https://github.com/Phsynnistro/fcg-orchestration/actions/workflows/demonstracao.yml?query=branch%3Aentrega-fase3-fiap) ou um ambiente com mais memória.

```bash
mkdir fcg && cd fcg
git clone --branch entrega-fase3-fiap https://github.com/Phsynnistro/fcg-orchestration.git
cd fcg-orchestration
bash scripts/clone-repos.sh
```

Se estiver usando o ZIP, extraia as cinco pastas no mesmo diretório e entre em `fcg-orchestration`. No Windows, prefira um caminho curto, como `F:\FCG`. Os scripts abaixo partem da pasta de orquestração.

### Kubernetes com Kind • demonstração completa

Use um cluster de laboratório vazio. O nome `fcg` é usado pelo Terraform. Se ele já existir, confira o contexto e os dados antes de reutilizá-lo. O procedimento não requer excluir clusters, volumes ou bancos.

```bash
kind create cluster --name fcg --config cluster/kind-config.yaml --wait 120s
kubectl config current-context   # deve imprimir kind-fcg
bash scripts/k8s-deploy.sh
(
  cd ../fcg-notifications-function
  TF_VAR_rabbitmq_password=fcg_dev_pwd bash scripts/deploy-kind.sh
)
kubectl -n fcg wait scaledobject/notifications-function --for=condition=Ready --timeout=120s
kubectl -n fcg get deploy,svc,scaledobject
curl -fsS http://127.0.0.1:8000/api/games
```

O primeiro script compila as três APIs, carrega suas imagens no Kind e aplica `k8s/`. O segundo instala a função em duas etapas. Primeiro o Terraform instala o KEDA e seus tipos de recurso. Depois cria filas, bindings, DLQs, segredo, Deployment e ScaledObject. O operador está em outro namespace e resolve `rabbitmq.fcg.svc.cluster.local`. Aguarde essa etapa antes de publicar eventos. Com filas vazias, `notifications-function` com `0/0` é o resultado esperado.

Em um terminal separado, rode `bash scripts/k8s-port-forward.sh` para as interfaces locais de diagnóstico. O mapeamento do Kind já publica o Kong. Em um cluster antigo sem esse mapeamento, rode também `kubectl -n fcg port-forward svc/kong-proxy 8000:80`. Use Ctrl+C para encerrar cada encaminhamento.

### Docker Compose • desenvolvimento local

```bash
docker compose config --quiet
docker compose up -d --build
docker compose ps -a
curl -fsS http://127.0.0.1:8000/api/games
```

O serviço `notifications-topology` deve encerrar com código zero. No Compose o host da função fica ativo, sem KEDA. O Kong reutiliza `kong/kong.yml` e troca os endereços Kubernetes por nomes e portas da rede Compose. Para encerrar sem remover volumes, use `docker compose down`. Rode os ambientes separadamente para evitar disputa de portas.

## 3. Reproduzir uma compra

```bash
node scripts/fase3.mjs
# Opcional, gerar tráfego por cerca de 90 segundos para o painel
TRAFEGO=1 node scripts/fase3.mjs
# Fluxo adicional com pagamento recusado e cadastro de jogo por administrador
bash scripts/e2e-flow.sh
```

No PowerShell 7, use `node scripts/fase3.mjs` e `pwsh ./scripts/e2e-flow.ps1`. O teste cria um usuário fictício a cada execução. Os registros de compra permanecem no laboratório. O roteiro manual está em [requests/fcg.http](requests/fcg.http).

| Etapa | Resultado que o teste exige |
|---|---|
| Entrada pelo Kong | `GET /metrics` dá 404. `GET /api/users/me` dá 401 sem JWT e 200 depois do login |
| Regra de negócio | Avaliar antes de adquirir o jogo dá 403. Quem responde é o catálogo |
| Compra | `POST /api/orders` dá 202. A consulta aguarda `Approved` e verifica o mesmo pedido em pagamento e biblioteca. Repetir a compra dá 409 |
| Persistência poliglota | O PostgreSQL confirma a posse. O `MongoDB.Driver` grava em `game_reviews`. O índice único por jogo e usuário evita duplicação |
| Cache distribuído | `PUT` cria a nota 5 (201) e depois altera para 4 (200). O resumo mantém a contagem e muda a distribuição. O teste apaga apenas a própria avaliação e confirma a restauração do resumo |

A edição invalida a chave do resumo no Redis. A próxima leitura agrega as notas no MongoDB e repõe o valor via `IDistributedCache` e StackExchange.Redis. O TTL é de 120 s para o resumo, 60 s para páginas e 300 s para o jogo. Uma falha de cache leva a consulta ao banco. Se a invalidação falhar, o dado anterior pode permanecer até o TTL.

## 4. Verificar a execução

| Interface | Como conferir |
|---|---|
| [Grafana](http://127.0.0.1:3000/d/fcg-apis/fcg) | `admin` / `fcg_dev_pwd` no laboratório. Selecione os últimos 5 minutos. Confira p50, p95, p99, requisições por serviço e status HTTP, erros 4xx e 5xx e acertos do cache |
| [Prometheus](http://127.0.0.1:9090/targets) | Alvos `users-api` e `catalog-api` ativos. Aguarde pelo menos quatro coletas para ler taxas |
| Grafana → Explore → Loki | Consulte `{app="notifications-function"} \|= "PaymentProcessed"`. Filtre pelo identificador do pedido impresso no teste |
| [RabbitMQ](http://127.0.0.1:15672) | `fcg` / `fcg_dev_pwd`. Inspecione `notifications-fn.user-created` e `notifications-fn.payment-processed` e suas DLQs |
| [Jaeger](http://127.0.0.1:16686) | Filtre por `catalog-api` e `POST /api/orders` para examinar a compra |

Um 401 rejeitado na borda não chega à API. Já uma proibição de negócio (403) aparece nas métricas do catálogo. As contagens de período usam `increase`, que estima o aumento dos contadores com base nas amostras. O p95 é calculado sobre os buckets combinados das réplicas.

```bash
kubectl -n fcg get deployment notifications-function -w
# Em outro terminal, execute node scripts/fase3.mjs
# Para inspecionar o cache enquanto a chave existir
kubectl -n fcg exec deploy/catalog-redis -- redis-cli --scan --pattern '*review-summary*'
```

Com as filas vazias, o KEDA espera 60 segundos antes de solicitar escala zero. O encerramento do pod é assíncrono. O Loki preserva os registros durante a retenção configurada mesmo depois da remoção do pod, enquanto o armazenamento do Loki existir.

## 5. Testes e manutenção

### Conferir a compra sem subir o ambiente

Na raiz deste repositório, com Node.js 22 ou superior, rode os dois comandos a seguir. Eles usam somente módulos nativos.

```bash
node scripts/conferir.cjs
node --test "scripts/validacao/*.test.cjs"
```

O primeiro lê os [registros da execução de referência](docs/evidencias/). Ele confere a entrada pelo Kong, a sequência da compra, a escala da função, o pedido nos logs, a edição da nota, a chave de cache e as métricas. O segundo testa os validadores com exemplos corretos e falhas intencionais.

Para conferir outra execução, extraia o artefato `evidencias-fcg` do GitHub Actions e passe a pasta que contém `http.json` como argumento de `node scripts/conferir.cjs`. Uma inconsistência encerra o comando com código 1. A conferência local verifica os arquivos salvos. O fluxo de integração cria um cluster e produz dados novos.

### Testes dos serviços e sincronização

```bash
for repo in users-api catalog-api payments-api notifications-function; do
  (cd "../fcg-$repo" && dotnet test -c Release) || exit 1
done
bash scripts/k8s-sync-manifests.sh --check
bash scripts/kong-sync-config.sh --check
bash scripts/monitoring-sync-dashboards.sh --check
```

O teste de integração usa um cluster descartável, Chrome e Playwright. Ele coleta requisições sem gravar o token, registros do Loki, réplicas, documentos, chaves e capturas do Grafana. Consulte [o fluxo automatizado](.github/workflows/demonstracao.yml) e [as verificações](scripts/evidencias.sh). Para alterações no painel ou nas rotas, execute o script de sincronização correspondente sem `--check` antes de aplicar os manifestos.

**Limites do laboratório.** Os segredos e a chave de desenvolvimento são públicos e servem somente para dados fictícios em ambiente isolado. Antes de expor um ambiente real, substitua credenciais e chaves, use TLS, restrinja redes e acessos, proteja o estado Terraform e remova dados pessoais dos logs. O Compose monta o socket Docker para o Alloy. No Kubernetes a leitura passa por RBAC. A aplicação inicializa o esquema com `EnsureCreated` quando não existem migrations. A transição para migrations requer um plano de migração do banco existente.
