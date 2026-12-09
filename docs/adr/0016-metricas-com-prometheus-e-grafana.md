# ADR-0016 — Métricas com Prometheus e Grafana (Opção A do Tech Challenge Fase 3)

**Contexto.** A Fase 3 exige visibilidade de **latência**, **contagem de requisições (total e por status code)** e
**taxa de erros** de UsersAPI e CatalogAPI, com duas opções: (A) Prometheus + Grafana implantados por manifestos
Kubernetes ou (B) APM gerenciado (Datadog/New Relic). A Fase 2 já tem OpenTelemetry para traces (ADR-0011).

**Decisão.** Opção A.
- **Instrumentação**: o próprio SDK do OpenTelemetry (`.WithMetrics(...)`) com `AddAspNetCoreInstrumentation()`,
  `AddHttpClientInstrumentation()`, `AddRuntimeInstrumentation()` e o **exporter Prometheus**
  (`OpenTelemetry.Exporter.Prometheus.AspNetCore`), publicado em `GET /metrics`.
- **Métrica-base**: o histograma `http.server.request.duration` que o ASP.NET Core (.NET 8+) já emite. No Prometheus
  ele vira `http_server_request_duration_seconds_{bucket,count,sum}`, com os rótulos `http_route` (template da rota),
  `http_request_method` e `http_response_status_code`. **Um único histograma responde as três perguntas** (método RED):
  - *Rate*: `rate(..._count[1m])`;
  - *Errors*: a mesma série filtrada por `http_response_status_code=~"5.."` dividida pelo total;
  - *Duration*: `histogram_quantile(0.95, sum by (le, service) (rate(..._bucket[1m])))`.
- **Coleta no Kubernetes**: descoberta de **pods** (`kubernetes_sd_configs`, `role: pod`) filtrada pelas anotações
  `prometheus.io/scrape|port|path`. RBAC mínimo: `Role` (não `ClusterRole`) só com leitura de pods/services/endpoints
  no namespace `fcg`.
- **Grafana provisionado como código**: datasource (uid fixo) e dashboard JSON versionados em `monitoring/grafana/`.
  O compose monta os arquivos; no K8s, `scripts/monitoring-sync-dashboards.sh` gera os ConfigMaps (o CI confere).
- **Métrica de negócio/infra própria**: `fcg.cache.lookups` (hit/miss/error do Redis, ADR-0018), criada com
  `System.Diagnostics.Metrics` e coletada pelo mesmo pipeline.

**Por que raspar o POD e não o Service?** O Service balanceia: cada scrape cairia em uma réplica diferente do HPA e o
Prometheus veria um contador que "sobe e desce" (cada pod tem o seu). Com descoberta de pods, cada réplica é uma série
própria (rótulo `pod`), e o `sum by (service)` agrega corretamente.

**Alternativas descartadas.**
- *prometheus-net*: popular e estável, mas duplicaria a instrumentação (traces em OTel, métricas em outra API).
  Com OTel, trocar Prometheus por OTLP/Datadog/New Relic é trocar o **exporter**, não reinstrumentar.
- *Opção B (Datadog/New Relic)*: entrega os três pilares prontos, mas depende de conta/trial e chave de API externa;
  a Opção A roda inteira no cluster local e mostra **como** a coleta funciona — mais didático para a disciplina.
- *Prometheus Operator / kube-prometheus-stack (Helm)*: padrão de produção, mas esconde exatamente o que a
  disciplina quer ensinar (scrape config, relabeling, RBAC) atrás de CRDs.
- *OpenTelemetry Collector entre apps e Prometheus*: útil em escala (um ponto de saída para vários backends);
  aqui seria mais uma peça sem ganho.

**Consequências.**
- ➕ Dashboard "FCG • APIs" com throughput, status codes (taxa e total no período), erro 4xx/5xx, p50/p95/p99 por
  serviço e p95 por rota, além do hit ratio do cache. Funciona igual no compose e no Kubernetes (rótulo `service`).
- ➕ Qualquer pod novo com as anotações entra no monitoramento — inclusive o Kong (plugin `prometheus`).
- ➖ O exporter Prometheus do OTel .NET ainda é **beta** (`1.21.0-beta.1`): a API pode mudar entre versões. Toda a
  família OpenTelemetry foi alinhada em 1.21.0 para evitar conflito de versões do núcleo.
- ➖ `/metrics` é anônimo. Mitigação: só é alcançável dentro do cluster (o gateway não tem rota para ele).
  Produção: NetworkPolicy permitindo apenas o Prometheus, ou porta separada.
- ➖ Prometheus com `emptyDir` (retenção de 2 dias): reiniciar o pod perde o histórico. Produção: PVC ou backend
  gerenciado (Azure Monitor managed Prometheus, Amazon Managed Prometheus).
- ➖ Sem alertas (Alertmanager) nesta versão — o dashboard tem limiares visuais (p95 > 300 ms, 5xx > 1%).
- Traces continuam no Jaeger via OTLP. Correção desta fase: a exportação OTLP passou a ser **só de traces**
  (`AddOtlpExporter` no `WithTracing`) em vez de `UseOtlpExporter`, que enviaria também métricas e logs ao Jaeger.
