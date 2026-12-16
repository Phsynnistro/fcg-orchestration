# Demonstração reproduzível • Fase 3

Use um banco de laboratório. Abra o [guia](../README.md), o painel Grafana, o Explore com Loki e dois terminais. No primeiro, rode `kubectl -n fcg get deploy notifications-function -w`. No segundo, execute `TRAFEGO=1 node scripts/fase3.mjs`. O teste não imprime o JWT.

| Tempo sugerido | Ação | O que explicar |
|---|---|---|
| 0–1 min | Exibir `kubectl -n fcg get svc` | A porta 8000 leva ao Kong. Os serviços de negócio são internos |
| 1–3 min | Comparar `GET /api/users/me` antes e depois do login | O gateway valida a assinatura. A API verifica se a pessoa pode realizar a ação. Diferenciar 401 de 403 |
| 3–5 min | Mostrar o pedido aceito e consultar biblioteca e pagamento | O 202 indica que a compra ainda depende do evento de pagamento. Vincular as consultas pelo pedido |
| 5–7 min | Mostrar a função ativada e filtrar o pedido no Loki | A fila existe antes do primeiro pod. O KEDA decide quantas réplicas criar. O host do Azure Functions consome a fila. O e-mail é simulado |
| 7–9 min | Comparar os resumos das notas antes e depois do PUT | O PostgreSQL verifica a posse. O MongoDB armazena o documento e agrega notas. A gravação invalida o resumo do Redis |
| 9–11 min | Navegar pelo Grafana, com atualização a cada 5 segundos | Ler p95, total por serviço, códigos, taxa de erro e acertos do Redis. Explicar por que o 401 da borda não é uma requisição do catálogo |
| 11–12 min | Conferir que a função voltou a zero | Os logs continuam consultáveis pelo Loki. Indicar os links para reproduzir a demonstração |

A janela de até 20 minutos permite detalhar uma repetição, se necessário. O desafio escolhe a opção A. O Jaeger é complementar.
