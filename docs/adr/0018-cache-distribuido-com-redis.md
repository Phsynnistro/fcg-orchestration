# ADR-0018 — Cache distribuído com Redis (cache-aside no Catalog)

**Contexto.** O enunciado da Fase 3 exige uma camada de cache distribuído (ex.: Redis) com `StackExchange.Redis` ou
`IDistributedCache`, para reduzir o round-trip ao banco principal. O CatalogAPI é o serviço mais **lido** (vitrine
anônima) e roda com 2+ réplicas pelo HPA.

**Decisão.** Redis 8 exclusivo do Catalog, acessado por **`IDistributedCache`**
(`Microsoft.Extensions.Caching.StackExchangeRedis`, que usa o `StackExchange.Redis` por baixo), no padrão
**cache-aside**:

| O que | Chave | TTL | Invalidação |
|---|---|---|---|
| Detalhe do jogo | `fcg:catalog:game:{id}` | 5 min | `Remove` após update/delete |
| Páginas da listagem (anônima) | `fcg:catalog:games-list:{versão}:{hash dos filtros}` | 60 s | nova **versão** do grupo a cada escrita |
| Resumo das avaliações (agregação Mongo) | `fcg:catalog:review-summary:{gameId}` | 2 min | `Remove` após criar/editar/remover avaliação |

Pontos de projeto (cada um é uma pergunta clássica de entrevista):
- **Por que distribuído e não `IMemoryCache`?** Com várias réplicas, cada pod teria o próprio cache: a invalidação feita
  em um pod não limparia os outros. O Redis é compartilhado.
- **Escreve no banco e DEPOIS invalida.** Invalidar antes abre uma janela para outra requisição recolocar o valor antigo.
- **Invalidação em massa por versão** (listagem): a versão entra no nome da chave; ao escrever, gera-se uma versão
  nova e as chaves antigas viram órfãs que expiram sozinhas. Evita `KEYS`/`SCAN` (caros e bloqueantes em produção).
- **TTL como rede de segurança**: se uma invalidação falhar ou houver corrida leitura×escrita, o dado velho vive no
  máximo o TTL. Staleness aceitável por tipo de dado é decisão de NEGÓCIO (por isso os TTLs são configuráveis).
- **Cache não derruba a API**: toda falha do Redis vira *miss* + log de aviso + métrica `error`.
  No `StackExchange.Redis`: `AbortOnConnectFail=false` (sobe mesmo sem Redis), `BacklogPolicy.FailFast` (o padrão
  enfileira comandos até o timeout e somaria segundos a cada requisição) e timeouts de 1–2 s. Testado: com o Redis
  parado, `GET /api/games/{id}` continuou respondendo 200 em ~3 ms.
- **Um `IConnectionMultiplexer` singleton**, compartilhado com o `IDistributedCache` (`ConnectionMultiplexerFactory`)
  e com o health check `redis` (fora da readiness: sem cache o serviço fica mais lento, não incorreto).
- **Não cacheia**: "não encontrado" (um jogo recém-criado apareceria só após o TTL), a visão de Admin com inativos,
  biblioteca e pedidos (dados por usuário e que precisam refletir a compra imediatamente).
- **Redis sem persistência** (`--save ""`, sem AOF, sem PVC) e com `maxmemory 128mb` + `allkeys-lru`: cache é
  descartável; cheio, ele descarta as chaves menos usadas.

**Alternativas descartadas.**
- *`IDatabase` do StackExchange.Redis direto*: necessário para INCR, sorted sets e pub/sub — que não usamos. A
  abstração permite testar com `MemoryDistributedCache` e trocar o provedor sem tocar na aplicação.
- *HybridCache (.NET 9+)*: L1 em memória + L2 distribuído, proteção contra *stampede* e invalidação por tags.
  É a evolução natural; ficou de fora para manter visível o mecanismo básico que a disciplina ensina.
- *Output caching do ASP.NET Core com Redis*: cacheia a resposta HTTP inteira; a invalidação fina por jogo/versão
  ficaria menos explícita.

**Consequências.**
- ➕ Leituras repetidas do catálogo e do resumo não tocam PostgreSQL/MongoDB; o painel "Cache Redis" do Grafana
  mostra o hit ratio por área (`fcg_cache_lookups_total`).
- ➖ Consistência eventual limitada pelo TTL (até 60 s na listagem em caso de falha de invalidação).
- ➖ Sem proteção contra *cache stampede*: N requisições simultâneas em miss vão N vezes ao banco.
- ➖ Redis com 1 réplica e sem senha rotacionada/TLS (desenvolvimento). Produção: Azure Cache for Redis/ElastiCache.
