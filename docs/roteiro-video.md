# Roteiro do vídeo — Fase 3 (≤ 20 min)

Cada bloco cobre um item do enunciado (*TC NETT – Fase 3*, seção "Entregáveis"). O limite de 20 minutos é
eliminatório: ensaie com cronômetro e deixe ~1 min de folga. Roteiro da Fase 2: [`roteiro-video-fase2.md`](roteiro-video-fase2.md).

**Antes de gravar (fora do vídeo):**

1. Suba tudo uma vez seguindo "Subir tudo no Kubernetes" no [README](../README.md#fase-3-em-1-minuto), para que
   nenhuma imagem seja baixada durante a gravação. Confirme `kubectl -n fcg get pods` todo `Running`.
2. Abra as abas: Grafana (`localhost:3000`, dashboard **FCG • APIs**, últimos 15 min, refresh 5 s), Prometheus
   (`localhost:9090/targets`), Jaeger (`localhost:16686`), RabbitMQ (`localhost:15672`).
3. Deixe 3 terminais prontos: (A) comandos, (B) `kubectl -n fcg get deploy notifications-function -w`,
   (C) `kubectl -n fcg logs -l app.kubernetes.io/name=notifications-function -f --tail=20` (fica vazio com 0 réplicas).
4. Feche tudo que consome RAM. Com 8 GB, use 1 réplica por API (ver nota "Máquina" no README).

| Tempo | Bloco | Item do enunciado | O que mostrar e dizer |
|---|---|---|---|
| 0:00–1:30 | Problema e visão geral | contexto | Os 4 problemas do enunciado (exposição, visibilidade, ociosidade, latência) e a resposta de cada um: tabela "Fase 3 em 1 minuto" do README. Diagrama em `docs/arquitetura.md` |
| 1:30–3:00 | Repositórios | "Códigos-fonte nos repositórios" | Os 5 repositórios. Novo: `fcg-notifications-function` (código + `infra/terraform`). No orquestrador: `kong/`, `k8s/60-*`, `k8s/61-*`, `k8s/70-*`, `monitoring/`, `docs/adr/0014–0018` |
| 3:00–4:30 | Gateway: configuração | "configuração versionada no repositório de orquestração" | `kong/kong.yml`: services, routes, plugin `jwt` (RS256, consumer = `iss`), `rate-limiting`. `kong-sync-config.sh` gera o ConfigMap; o CI roda `--check`. `kubectl -n fcg get svc`: só `kong-proxy` é NodePort, as APIs são `ClusterIP` |
| 4:30–7:30 | Gateway: roteamento e segurança | "Realizar requisições via Gateway, mostrando o roteamento e a segurança" | `./scripts/gateway-smoke.sh`: rota pública → Catalog; login → Users (o token nasce); `/health` e `/scalar` não expostos; **sem token 401, token forjado 401, token adulterado 401, token válido 200**; escrita no catálogo sem token 401; autorização (papel Admin) continua na API; **429** no login. Explique: gateway **autentica**, API **autoriza** |
| 7:30–11:00 | Função serverless | "Demonstrar a Função Serverless sendo acionada e exibir seus logs" | Terminal B mostra `0/0`. Rode o e2e **pelo gateway** (comando 5 do README). B: réplicas **0 → 1**; C: e-mails de boas-vindas e de compra aprovada. **Logs na plataforma centralizada:** ver observação abaixo. **Jaeger**: trace `POST /api/orders` com o span `notifications-fn.payment-processed process` dentro da compra. Após ~60 s com as filas vazias, volta a **0** (`cooldown_seconds` do Terraform). Mostre `infra/terraform/10-function` (filas, DLQ, ScaledObject) |
| 11:00–14:30 | Observabilidade (Opção A) | "mostrar o dashboard do Grafana com métricas em tempo real" | `./scripts/generate-traffic.sh` em background. Prometheus › Targets: users e catalog **UP**. Grafana: req/s por serviço e status code, total por status, **taxa de erro 4xx/5xx**, **latência p50/p95/p99**. Provoque 5xx: `kubectl -n fcg scale deploy/catalog-db --replicas=0` por 30 s e volte a 1. Mostre uma PromQL (README) e diga por que um histograma responde as 3 perguntas |
| 14:30–17:30 | NoSQL e cache | "Explicar como o NoSQL foi integrado à arquitetura" | Por que avaliações em **MongoDB** (documento inteiro, campos opcionais, volume, agregação) e compra em PostgreSQL (transação + outbox). `PUT /api/games/{id}/reviews/me` pelo gateway (403 sem o jogo, 201 com o jogo), `GET .../reviews/summary`. **Redis**: cache-aside com TTL e invalidação na escrita; mostre as chaves `fcg:catalog:*` e o painel de hit ratio. Degradação: Redis fora → Catalog continua respondendo |
| 17:30–19:00 | Decisões e trade-offs | — | ADRs 0014–0018 em uma frase cada. Honestidade: KEDA é serverless no modelo de programação e na escala a zero, não no faturamento; a mesma imagem roda no Azure Container Apps |
| 19:00–19:30 | Encerramento | — | O que melhoraria com mais tempo (ex.: Loki para logs, alertas no Grafana) |

> **Observação sobre "logs na plataforma centralizada":** na Opção A o enunciado só exige métricas. Mostre os logs
> da função agregados por label (`kubectl logs -l ...` junta todas as réplicas) e o **trace da função no Jaeger**,
> que é centralizado. Se o Loki for adicionado ao Grafana, troque esse trecho por Grafana › Explore › Loki,
> filtrando `{app="notifications-function"}`.

## Perguntas que você deve saber responder (sem consultar)

1. Por que o gateway valida o JWT e a API valida de novo? → defesa em profundidade; o gateway autentica, a API autoriza.
2. Por que o plugin `jwt` e não OIDC/JWKS? → `openid-connect` é só no Kong Enterprise (ADR-0014).
3. Onde está o "serverless" se roda no meu cluster? → modelo de programação (só a função) + escala a zero pelo KEDA (ADR-0015).
4. Por que a função tem filas próprias (`notifications-fn.*`) com DLQ? → mensagem com erro não trava a fila nem se perde.
5. Por que Prometheus puxa (pull) em vez de a API empurrar? → descoberta por anotação dos pods, cada réplica do HPA vira uma série.
6. Por que avaliações no Mongo e pedidos no Postgres? → forma do dado e necessidade de transação (ADR-0017).
7. O que acontece se o Redis cair? → cache-aside: o Catalog lê do banco; `/health` fica `Degraded` (ADR-0018).
