# ADR-0014 — API Gateway com Kong OSS em modo DB-less

**Contexto.** Fase 3: *"Introduza um API Gateway como a única porta de entrada [...] O Gateway será responsável por
receber todas as requisições externas, validar token JWT e rotear para UsersAPI e CatalogAPI"*, com a configuração
(rotas, políticas) **versionada no repositório de orquestração**. Os tokens já são JWT RS256 emitidos pelo UsersAPI,
com a chave pública publicada em JWKS (ADR-0005).

**Decisão.**
1. **Kong Gateway OSS 3.9.5**, implantado por manifestos em `k8s/70-kong-*` (ConfigMap, Deployment, Service, HPA).
2. **Modo DB-less**: rotas, plugins e consumers ficam num arquivo declarativo, `kong/kong.yml` — a fonte da verdade.
   `scripts/kong-sync-config.sh` embute o arquivo no ConfigMap `kong-declarative-config` e grava o SHA-256 dele numa
   anotação do template do pod, para que `kubectl apply -f .` faça rolling update quando a configuração muda.
3. **Validação do JWT com o plugin `jwt`**: um Consumer `fcg-users-api` representa o **emissor**; sua credencial
   `jwt_secret` tem `key = fcg-users-api` (a claim `iss`), `algorithm = RS256` e a **chave pública** em PEM. O plugin
   verifica assinatura, `exp` e `nbf`, e rejeita tokens com validade acima de 3600 s.
4. **Rotas por método + caminho**, com `strip_path: false` (o caminho chega intacto às APIs):

   | Rota | Método | Caminho | Destino | JWT |
   |---|---|---|---|---|
   | `users-login` | POST | `~/api/auth/login$` | UsersAPI | não (o token nasce aqui) |
   | `users-register` | POST | `~/api/users$` | UsersAPI | não |
   | `users-protected` | GET | `/api/users` | UsersAPI | sim |
   | `catalog-games-read` | GET | `/api/games` | CatalogAPI | não (vitrine) |
   | `catalog-games-write` | POST, PUT, DELETE | `/api/games` | CatalogAPI | sim |
   | `catalog-orders-library` | GET, POST | `/api/orders`, `/api/library` | CatalogAPI | sim |
   | `payments-read` | GET | `/api/payments` | PaymentsAPI | sim |

   As rotas públicas de escrita usam regex **ancorada** (`$`): com um prefixo simples, `POST /api/users/qualquer-coisa`
   também casaria a rota sem token.
5. **Políticas de borda (plugins globais)**: `correlation-id` (X-Correlation-ID), `request-size-limiting` (1 MB),
   `rate-limiting` (300/min por IP; 10/min no login e no cadastro) e `prometheus` (`/metrics` na porta 8100).
6. **Exposição**: só o `kong-proxy` é exposto (NodePort 30080 → `localhost:8000` no Kind). As APIs continuam ClusterIP.
   A Admin API escuta em `127.0.0.1` dentro do pod: dá para inspecionar via `kubectl port-forward`, mas ela não fica
   acessível pela rede.

**Por que DB-less e não Kong com PostgreSQL (como nas aulas)?**
Nas aulas, o Kong usa banco e é configurado pela Admin API ou por uma GUI (Konga/King). Isso conflita com o requisito
"configuração versionada": o estado real fica no banco, e um clique na GUI muda o gateway sem deixar rastro no Git.
No DB-less, **o Git é o estado**: revisão por PR, diff, rollback com `git revert`, e nenhum banco a mais para operar.
O custo: a Admin API fica somente-leitura para rotas e serviços, e Konga/King não editam nada (só servem para visualizar).

**Por que não o Kong Ingress Controller (KIC)?**
O KIC traduz recursos `Ingress`/`KongPlugin`/`KongConsumer` em configuração do Kong. É o caminho idiomático em
produção, mas exige Helm (ou um manifesto gigante com CRDs) e quebraria o contrato do repositório,
`cd k8s && kubectl apply -f .` (ADR-0013). Para quatro serviços, o arquivo declarativo é mais simples de ler e de
explicar. Migrar depois é mecânico: cada bloco do `kong.yml` vira um CRD.

**Por que o plugin `jwt` e não o `openid-connect`?**
O `openid-connect`, que baixa o JWKS automaticamente, é **Enterprise**. No OSS, o `jwt` exige a chave pública
configurada. A chave pública não é segredo (é a mesma do `/.well-known/jwks.json`), então pode ficar versionada.
O risco real é a **dessincronização**: quem rotaciona a chave privada do UsersAPI e esquece do Kong derruba todas as
rotas protegidas com 401. Mitigação: `kong-sync-config.sh --check`, que roda no CI, deriva a pública da privada do
Secret do UsersAPI e falha se as duas não baterem.

**Defesa em profundidade: as APIs continuam validando o token.**
O gateway faz a **autenticação** (o token é legítimo, foi emitido por nós e não expirou). As APIs continuam com
`JwtBearer` e fazem a **autorização** (o usuário é Admin? o pedido é dele?), além de checar `aud`, que o plugin `jwt`
não valida. Se alguém chegar a um pod sem passar pelo Kong (outro pod comprometido, ou um `port-forward`), a API
ainda recusa. É a lógica de *zero trust*: a rede interna não é considerada confiável.

**Consequências.**
- ➕ Uma porta de entrada, um lugar para políticas transversais (limites, correlação, métricas) e tokens inválidos
  barrados antes de gastar CPU nas APIs.
- ➕ Gateway sem estado: escala horizontalmente pelo HPA e cada réplica é descartável.
- ➖ O token é validado duas vezes (gateway e API). O custo é de microssegundos (RSA verify), e é o preço da
  defesa em profundidade.
- ➖ Com `rate-limiting` em `policy: local`, cada réplica conta separadamente: com N pods, o teto efetivo é cerca de
  N vezes o configurado. Para um teto global exato, use `policy: redis`, que custa uma ida ao Redis por requisição.
- ⚠ **O IP do cliente nas APIs passa a ser o do Kong.** Sem tratamento, o rate limiting do UsersAPI (20/min por IP)
  veria todos os clientes como um só. Resolvido no UsersAPI com `UseForwardedHeaders`: o `X-Forwarded-For` só é aceito
  de redes confiáveis (`ForwardedHeaders__KnownNetworks__0=10.0.0.0/8`, a rede de pods) e com `ForwardLimit = 1`.
  O Kong **acrescenta** o IP real ao fim do cabeçalho, então vale a entrada que ele escreveu, e um cliente que forja
  `X-Forwarded-For` não escapa do limite. Ficam duas camadas: 10/min por IP no gateway e 20/min por IP na API.
- ➖ Sem TLS na borda (laboratório local). Em nuvem: `type: LoadBalancer` + certificado no balanceador ou no Kong.

**Como provar (vídeo).** `./scripts/gateway-smoke.sh`: rota pública, login, 404 para endpoints internos, 401 sem
token, 401 com token **forjado** (outra chave) e **adulterado** (payload alterado), 200 com token válido, roteamento
para Catalog/Payments e 429 no login. Depois, o fluxo de negócio inteiro pelo gateway:
`USERS_URL=http://localhost:8000 CATALOG_URL=http://localhost:8000 PAYMENTS_URL=http://localhost:8000 ./scripts/e2e-flow.sh`.
