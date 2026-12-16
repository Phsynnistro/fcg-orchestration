# Matriz de requisitos • Fase 3

O enunciado define as funcionalidades nas páginas 3 a 5 e os entregáveis nas páginas 6 e 7. A referência do código é a branch `entrega-fase3-fiap` de cada repositório.

| Exigência | Onde conferir | Evidência esperada |
|---|---|---|
| Ponto único de entrada | [NodePort do Kong](../k8s/70-kong-04-service.yaml), [Compose](../docker-compose.yml) | Só o Kong publica a interface de negócio. O arquivo `services.txt` identifica os serviços internos como ClusterIP |
| Validar JWT e rotear Users e Catalog | [Kong](../kong/kong.yml) e [teste de aceitação](../scripts/fase3.mjs) | Perfil sem JWT retorna 401 e com JWT retorna 200. A vitrine pública retorna 200 e `/metrics` retorna 404 no gateway |
| Substituir NotificationsAPI | [Gatilhos diretos do RabbitMQ](https://github.com/Phsynnistro/fcg-notifications-function/tree/entrega-fase3-fiap/src/Fcg.Notifications.Function/Functions) | `UserCreated` e `PaymentProcessed` nos logs de `notifications-function`. Não há Deployment da antiga API |
| Repositório e IaC próprios | [Terraform da função](https://github.com/Phsynnistro/fcg-notifications-function/tree/entrega-fase3-fiap/infra/terraform) | `00-keda` instala o operador. `10-function` configura filas, bindings, DLQ, gatilhos, Deployment e escala. Conferir `keda.txt` e `replicas.txt` |
| Opção A, métricas das duas APIs | [Instrumentação Users](https://github.com/Phsynnistro/fcg-users-api/tree/entrega-fase3-fiap/src/Fcg.Users.Api/Infrastructure/Observability) e [Catalog](https://github.com/Phsynnistro/fcg-catalog-api/tree/entrega-fase3-fiap/src/Fcg.Catalog.Api/Infrastructure/Observability) | Prometheus consulta `/metrics`. `contagem.json` separa séries por serviço e código HTTP |
| Implantar Prometheus e Grafana em Kubernetes | [Manifestos de prefixo 60 e 61](../k8s/) e [painel](../monitoring/grafana/dashboards/fcg-apis.json) | Painéis 2 a 5 para vazão, 5xx, p95 e total. Painéis 7 a 10 para séries, códigos e erros. Painéis 12 e 13 para percentis |
| Logs centralizados da função | [Alloy](../monitoring/alloy/config.k8s.alloy) e [Loki](../monitoring/loki/loki.yml) | Pesquisar o pedido do teste em Explore. `loki.json` contém as linhas coletadas pelo Grafana |
| MongoDB com driver oficial | [Adaptador MongoDB.Driver](https://github.com/Phsynnistro/fcg-catalog-api/tree/entrega-fase3-fiap/src/Fcg.Catalog.Api/Infrastructure/NoSql) | `mongo.txt` e `http.json` relacionam a nota no documento e a distribuição por nota no resumo |
| Redis distribuído | [Adaptador IDistributedCache](https://github.com/Phsynnistro/fcg-catalog-api/tree/entrega-fase3-fiap/src/Fcg.Catalog.Api/Infrastructure/Caching) | `redis.txt` traz chave e TTL. `cache.json` mostra acertos e consultas ao banco. A edição mantém o número de avaliações |
| Fontes, guia e vídeo | [README central](../README.md) e [roteiro](roteiro-video.md) | O relatório do portal reúne a identificação, os cinco repositórios, a documentação e o vídeo |

O [fluxo de integração](../.github/workflows/demonstracao.yml) produz o artefato `evidencias-fcg`. Uma execução interrompida pode ter arquivos parciais. Confira a conclusão do trabalho antes de usar os resultados. A retenção do artefato é temporária.
