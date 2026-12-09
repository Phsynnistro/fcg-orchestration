# ADR-0019 — Logs centralizados com Loki e Grafana Alloy

**Contexto.** A Opção A (ADR-0016) cobre métricas; os traces já estão no Jaeger (ADR-0011). Mas o entregável da
Fase 3 pede para *"demonstrar a Função Serverless sendo acionada e exibir seus logs na plataforma centralizada"*.
`kubectl logs` não é plataforma centralizada: só vê pods vivos, e as réplicas da função somem quando o KEDA volta a
zero, levando os logs junto. Faltava o terceiro pilar da observabilidade.

**Decisão.** Loki + Grafana Alloy, consultados no mesmo Grafana das métricas.
- **Loki 3.7 monolítico** (`k8s/62-loki-*`): indexa só labels, não o texto, por isso é leve. Dados em `emptyDir`,
  retenção de 72 h. Configuração única em `monitoring/loki/loki.yml` (compose monta; K8s recebe por ConfigMap gerado).
- **Grafana Alloy 1.22** (`k8s/63-alloy-*`) como coletor. Lê os logs **pela API do Kubernetes**
  (`loki.source.kubernetes`): um Deployment com `Role` de leitura de `pods` e `pods/log` no namespace `fcg`, sem
  DaemonSet, sem `hostPath` e sem privilégios. No compose, o mesmo papel é feito pelo socket do Docker.
- **Labels**: `namespace`, `app` (= `app.kubernetes.io/name`), `pod`, `container`. Poucos e de baixa cardinalidade;
  ids de pedido e usuário ficam no texto e são buscados com filtro (`|=`), nunca como label.
- **Datasource provisionado** (`uid: fcg-loki`) ao lado do Prometheus.

Consulta da demonstração: `{app="notifications-function"} |~ "E-MAIL ENVIADO|Para:|Assunto:"`.

**Por que Alloy e não Promtail?** O Promtail entrou em LTS em 2025 e chegou ao fim de vida; o Alloy é o sucessor
oficial e também fala OTLP, Prometheus e Pyroscope (um agente só, se a stack crescer).

**Alternativas descartadas.**
- *Só `kubectl logs` + Jaeger*: não atende o "plataforma centralizada" e perde os logs das réplicas encerradas.
- *Elasticsearch/OpenSearch + Kibana*: indexação de texto completo, mas pede GBs de RAM; inviável no Kind de 8 GB.
- *Exportar logs via OTLP para um coletor*: exigiria mexer no código de todos os serviços; o Alloy lê o stdout
  que já existe, sem alterar nenhuma aplicação.

**Consequências.** +~350 MB de RAM no cluster (Loki 256 Mi de limite, Alloy 192 Mi). Logs se perdem se o pod do
Loki reiniciar (aceitável em estudo; produção usaria object storage). Uma réplica de Alloy é ponto único de coleta:
se cair, as linhas do período não são reenviadas após o container de origem terminar.
