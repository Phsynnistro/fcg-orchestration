#!/usr/bin/env bash
# =============================================================================
#  Prova, pelo API Gateway, os três requisitos da Fase 3: (1) entrada única, (2) validação de JWT,
#  (3) roteamento para UsersAPI e CatalogAPI. Serve como roteiro da parte "gateway" do vídeo.
#
#    ./scripts/gateway-smoke.sh                         # gateway em http://localhost:8000
#    GATEWAY_URL=http://localhost:30080 ./scripts/gateway-smoke.sh   # Docker Desktop (NodePort)
#
#  Requer: curl, jq, openssl. O ambiente precisa estar no ar (./scripts/k8s-deploy.sh).
#  Para o fluxo de negócio completo PELO gateway:
#    USERS_URL=http://localhost:8000 CATALOG_URL=http://localhost:8000 PAYMENTS_URL=http://localhost:8000 ./scripts/e2e-flow.sh
# =============================================================================
set -euo pipefail

GW="${GATEWAY_URL:-http://localhost:8000}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@fcg.local}"
ADMIN_PASSWORD="${ADMIN_PASSWORD:-Admin@12345}"

for bin in curl jq openssl; do command -v "$bin" >/dev/null || { echo "$bin é necessário"; exit 1; }; done

title() { printf '\n\033[1;35m━━━ %s ━━━\033[0m\n' "$*"; }
step()  { printf '\n\033[1;36m▶ %s\033[0m\n' "$*"; }
ok()    { printf '\033[1;32m✔ %s\033[0m\n' "$*"; }
fail()  { printf '\033[1;31m✖ %s\033[0m\n' "$*" >&2; exit 1; }

# http MÉTODO URL [CORPO] [TOKEN] → $STATUS, $BODY, $HEADERS
http() {
  local hdr; hdr="$(mktemp)"
  local args=(-sS -X "$1" -D "$hdr" -w $'\n%{http_code}' -H 'Content-Type: application/json')
  [[ -n "${4:-}" ]] && args+=(-H "Authorization: Bearer $4")
  [[ -n "${3:-}" ]] && args+=(-d "$3")
  local response; response="$(curl "${args[@]}" "$2")"
  STATUS="${response##*$'\n'}"; BODY="${response%$'\n'*}"; HEADERS="$(tr -d '\r' < "$hdr")"; rm -f "$hdr"
}
expect() { [[ "$STATUS" == "$1" ]] || { echo "$BODY"; fail "HTTP $STATUS (esperado $1)"; }; ok "HTTP $STATUS ${2:-}"; }
header() { grep -i "^$1:" <<<"$HEADERS" | head -1 | cut -d' ' -f2-; }

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
# Assina um JWT RS256 com uma chave QUALQUER (não a do UsersAPI): simula um atacante forjando tokens.
forge_token() {
  local key; key="$(mktemp)"
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$key" 2>/dev/null
  local now; now="$(date +%s)"
  local h p
  h="$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)"
  p="$(printf '{"iss":"fcg-users-api","aud":"fcg","sub":"00000000-0000-0000-0000-000000000001","role":"Admin","nbf":%s,"exp":%s}' "$now" "$((now + 600))" | b64url)"
  local s; s="$(printf '%s.%s' "$h" "$p" | openssl dgst -sha256 -sign "$key" | b64url)"
  rm -f "$key"; printf '%s.%s.%s' "$h" "$p" "$s"
}

title "1) ENTRADA ÚNICA E ROTEAMENTO"
step "GET $GW/api/games  (rota pública → CatalogAPI, sem token)"
http GET "$GW/api/games?pageSize=3"
expect 200 "— roteado para o CatalogAPI"
echo "  X-Correlation-ID: $(header X-Correlation-ID)   (gerado pelo gateway, repassado à API)"
echo "  X-Kong-Upstream-Latency: $(header X-Kong-Upstream-Latency) ms | X-Kong-Proxy-Latency: $(header X-Kong-Proxy-Latency) ms"
grep -qi 'kong/' <<<"$(header Server) $(header Via)" || ok "o gateway não anuncia produto/versão (sem 'Server: kong/x.y' nem 'Via')"

step "POST $GW/api/auth/login  (rota pública → UsersAPI: é aqui que o token nasce)"
http POST "$GW/api/auth/login" "{\"email\":\"$ADMIN_EMAIL\",\"password\":\"$ADMIN_PASSWORD\"}"
expect 200 "— roteado para o UsersAPI"
TOKEN="$(jq -r .accessToken <<<"$BODY")"
echo "  claims: $(cut -d. -f2 <<<"$TOKEN" | tr '_-' '/+' | { b=$(cat); while (( ${#b} % 4 )); do b+='='; done; echo "$b"; } | openssl base64 -d -A | jq -c '{iss,aud,role,exp}')"

step "Endpoints internos NÃO existem para fora: /health, /scalar, /.well-known/jwks.json"
for path in /health /scalar /.well-known/jwks.json; do
  http GET "$GW$path"; expect 404 "$path — $(jq -r .message <<<"$BODY" 2>/dev/null)"
done

title "2) VALIDAÇÃO DE JWT NO GATEWAY"
step "GET $GW/api/users/me  SEM token"
http GET "$GW/api/users/me"
expect 401 "— $(jq -r .message <<<"$BODY") (barrado no Kong; a API nem foi chamada)"

step "GET $GW/api/users/me  com token FORJADO (iss correto, assinado com outra chave, role=Admin)"
http GET "$GW/api/users/me" "" "$(forge_token)"
expect 401 "— $(jq -r .message <<<"$BODY")"

step "GET $GW/api/users/me  com token VÁLIDO cujo payload foi adulterado (role → SuperAdmin)"
IFS=. read -r H P S <<<"$TOKEN"
TAMPERED_P="$(printf '%s' "$P" | tr '_-' '/+' | { b=$(cat); while (( ${#b} % 4 )); do b+='='; done; echo "$b"; } | openssl base64 -d -A | jq -c '.role="SuperAdmin"' | b64url)"
http GET "$GW/api/users/me" "" "$H.$TAMPERED_P.$S"
expect 401 "— $(jq -r .message <<<"$BODY")"

step "GET $GW/api/users/me  com token VÁLIDO (emitido pelo UsersAPI)"
http GET "$GW/api/users/me" "" "$TOKEN"
expect 200 "— $(jq -r .email <<<"$BODY")"

# A configuração da origem do JWT é conferida sem colocar dados de autenticação no URL.
grep -Fq 'uri_param_names: []' "$(dirname "$0")/../kong/kong.yml" || fail "JWT em parâmetros de URL habilitado"
ok "JWT restrito ao cabeçalho Authorization"

title "3) ROTEAMENTO DAS ROTAS PROTEGIDAS"
step "GET $GW/api/library  → CatalogAPI"
http GET "$GW/api/library" "" "$TOKEN"; expect 200
step "GET $GW/api/orders  → CatalogAPI"
http GET "$GW/api/orders" "" "$TOKEN"; expect 200
step "POST $GW/api/games  sem token → 401 no gateway (escrita no catálogo é protegida)"
http POST "$GW/api/games" '{"title":"x"}'; expect 401
step "GET $GW/api/users  com token válido → a AUTORIZAÇÃO (papel Admin) continua na API"
http GET "$GW/api/users?pageSize=2" "" "$TOKEN"; expect 200 "— Admin vê a lista"

title "4) RATE LIMITING NA BORDA (login: 10/min por IP)"
step "Disparando logins inválidos até o gateway responder 429"
got429=""
for i in $(seq 1 25); do
  http POST "$GW/api/auth/login" '{"email":"bruteforce@fcg.local","password":"errada"}'
  if [[ "$STATUS" == "429" ]]; then got429=$i; break; fi
done
[[ -n "$got429" ]] || fail "nenhum 429 em 25 tentativas"
ok "HTTP 429 na tentativa $got429 (com 2+ réplicas e policy local, cada pod conta separado) — RateLimit-Remaining: $(header RateLimit-Remaining)"

printf '\n\033[1;32m✅ Gateway OK: entrada única, JWT validado na borda, roteamento para Users e Catalog.\033[0m\n'
