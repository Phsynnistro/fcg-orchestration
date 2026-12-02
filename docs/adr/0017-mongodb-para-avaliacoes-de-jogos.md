# ADR-0017 — MongoDB para avaliações de jogos (persistência poliglota)

**Contexto.** O enunciado da Fase 3 exige MongoDB ou DynamoDB, com driver oficial, para "dados flexíveis ou de alta
volumetria (catálogo expandido, logs de eventos, perfis de usuário ou sistema de avaliações)". O catálogo, as compras
e a biblioteca já estão no PostgreSQL com transações e outbox (ADR-0003/0004) — e **devem continuar lá**.

**Decisão.** Criar o **sistema de avaliações de jogos** no `catalog-api`, persistido em **MongoDB 8** com o driver
oficial `MongoDB.Driver` 3.x, numa coleção `game_reviews` no banco `fcg_catalog` (Mongo exclusivo do Catalog).

Por que avaliações (e não migrar algo que já existe)?
- **Formato de documento**: nota, comentário, tags (lista) e campos opcionais (`hoursPlayed`) — o documento é lido e
  gravado inteiro; não há JOIN. Em SQL, tags pediriam tabela filha e opcionais virariam colunas quase todas NULL.
- **Volume e padrão de acesso**: muitas escritas pequenas, leitura sempre "por jogo, mais recentes primeiro" e uma
  agregação (média/distribuição). Isso cabe em dois índices e um pipeline `$match` → `$group` executado no servidor.
- **Nenhuma invariante transacional com o resto**: a avaliação não altera pedido nem biblioteca. Mover pedidos ou
  biblioteca para o Mongo perderia a transação com o outbox — trocaria consistência por moda.

**Como foi implementado.**
- Domínio sem dependência do Mongo (`Domain/Reviews/GameReview.cs`); modelo de persistência separado
  (`Infrastructure/NoSql/GameReviewDocument.cs`) com `schemaVersion` e `[BsonExtraElements]` para evolução de schema.
- Porta `IGameReviewRepository` na aplicação e adaptador `MongoGameReviewRepository` na infraestrutura.
- **Unicidade (jogo, usuário) garantida por índice único** (`ux_game_user`), não por "consultar antes de inserir" —
  só o banco garante unicidade sob concorrência. Violação vira 409.
- Índice `ix_game_createdAt` (gameId asc, createdAt desc) atende filtro + ordenação da listagem.
- Escrita por `ReplaceOne` com `IsUpsert` (um comando atômico no documento). A API expõe `PUT /reviews/me`
  (idempotente: substitui a avaliação inteira) — o dono vem do token, nunca da URL (evita IDOR).
- **Regra que cruza bancos**: só avalia quem tem o jogo na biblioteca (consulta no PostgreSQL). Não há transação
  distribuída porque a escrita acontece em um banco só.
- `MongoClient` singleton; `ServerSelectionTimeout` de 5 s (padrão do driver: 30 s); usuário de aplicação com
  `readWrite` apenas em `fcg_catalog` (o root só cria esse usuário no init).
- Índices criados por um `BackgroundService` com retry e backoff — o Mongo pode subir depois da API.
- Traces do Mongo no Jaeger pela instrumentação nativa do driver (`MongoTelemetry.ActivitySourceName`).
- Health check `mongodb` em `/health`, **fora** da readiness: Mongo fora derruba só as avaliações.

**Alternativas descartadas.**
- *DynamoDB*: exigiria conta AWS (ou LocalStack) e modelagem por chave de partição; o restante do ambiente é local.
- *Perfis de usuário no Users*: os dados de usuário são pequenos e estruturados — o ganho do documento seria nulo.
- *Log de eventos de domínio*: bom caso de alta volumetria, mas sem leitura pela API não haveria o que demonstrar.
- *JSONB no PostgreSQL*: resolveria o schema flexível sem outro banco — é o argumento "boring" honesto. Não atende ao
  requisito obrigatório do enunciado, e é o primeiro ponto a citar se perguntarem "precisava de outro banco?".

**Consequências.**
- ➕ Endpoints: `GET /api/games/{id}/reviews`, `GET .../reviews/summary`, `PUT|DELETE .../reviews/me`.
- ➕ O vídeo mostra persistência poliglota real: Postgres (verdade transacional), Mongo (documentos), Redis (cache).
- ➖ Mais um componente com estado para operar (backup, upgrade). Em produção: Atlas ou Cosmos DB for MongoDB.
- ➖ Mongo com 1 réplica (Deployment + PVC, como os Postgres — ADR-0010): sem replica set não há failover nem
  transações multi-documento. Suficiente para o escopo; produção pediria replica set (StatefulSet/Operator).
- ➖ Se um jogo for desativado, as avaliações continuam no Mongo (histórico); a listagem pública não filtra por jogo
  ativo — decisão consciente para esta versão.
