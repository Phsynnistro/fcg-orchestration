#!/usr/bin/env bash
# =============================================================================
#  Gera o ConfigMap do Kong a partir de kong/kong.yml (a fonte da verdade do gateway).
#
#    ./scripts/kong-sync-config.sh           # gera k8s/70-kong-02-declarative-config.yaml e atualiza o hash
#    ./scripts/kong-sync-config.sh --check   # só verifica (exit 1 se houver problema) — use no CI
#
#  O que é verificado/gerado:
#   1. A chave pública RS256 em kong/kong.yml corresponde à chave PRIVADA do Secret do UsersAPI
#      (k8s/20-users-api-02-secrets.yaml). Se alguém rotacionar a chave e esquecer o Kong, TODO request
#      autenticado tomaria 401 no gateway — o --check pega isso antes do deploy.
#   2. O ConfigMap k8s/70-kong-02-declarative-config.yaml é exatamente kong/kong.yml embutido.
#   3. A anotação fcg.dev/kong-config-sha256 do Deployment bate com o SHA-256 do kong.yml (força o rollout).
#   4. (se houver Docker) "kong config parse" valida o arquivo com o próprio Kong da versão usada no cluster.
#
#  Requer: openssl, sha256sum (ou shasum), sed. Docker é opcional.
# =============================================================================
set -euo pipefail
ORCH="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ORCH/kong/kong.yml"
CM="$ORCH/k8s/70-kong-02-declarative-config.yaml"
DEPLOY="$ORCH/k8s/70-kong-03-deployment.yaml"
USERS_SECRET="$ORCH/k8s/20-users-api-02-secrets.yaml"
KONG_IMAGE="kong:3.9.5"
CHECK="${1:-}"
status=0

ok()   { printf '\033[1;32m✔ %s\033[0m\n' "$*"; }
bad()  { printf '\033[1;31m✖ %s\033[0m\n' "$*" >&2; status=1; }
sha()  { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# --- 1. chave pública do Kong × chave privada do UsersAPI ----------------------------------------------
private_b64="$(sed -n 's/^ *Jwt__PrivateKey: *"\(.*\)"/\1/p' "$USERS_SECRET")"
[[ -n "$private_b64" ]] || { bad "Jwt__PrivateKey não encontrada em ${USERS_SECRET#$ORCH/}"; exit 1; }
expected_pub="$(printf '%s' "$private_b64" | openssl base64 -d -A | openssl pkey -inform DER -pubout 2>/dev/null | tr -d '\r')"
actual_pub="$(sed -n '/-----BEGIN PUBLIC KEY-----/,/-----END PUBLIC KEY-----/p' "$SRC" | sed 's/^ *//')"
if [[ "$expected_pub" == "$actual_pub" ]]; then
  ok "chave pública do Kong corresponde à chave privada do UsersAPI"
else
  bad "a rsa_public_key de kong/kong.yml NÃO corresponde à Jwt__PrivateKey do UsersAPI. Cole esta no kong.yml:"
  echo "$expected_pub" >&2
fi

# --- 2. ConfigMap gerado -------------------------------------------------------------------------------
tmp="$(mktemp)"; trap 'rm -f "$tmp" "$tmp.deploy"' EXIT
{
  cat <<'HEADER'
# =============================================================================
#  GERADO por scripts/kong-sync-config.sh a partir de kong/kong.yml — NÃO EDITE ESTE ARQUIVO.
#  Edite kong/kong.yml e rode o script (o CI falha se os dois divergirem).
#
#  Por que ConfigMap? Em DB-less o Kong lê a configuração de um ARQUIVO; montar o ConfigMap como volume
#  coloca esse arquivo no pod (/kong/declarative/kong.yml) sem embutir nada na imagem.
# =============================================================================
apiVersion: v1
kind: ConfigMap
metadata:
  name: kong-declarative-config
  namespace: fcg
  labels:
    app.kubernetes.io/name: kong
    app.kubernetes.io/part-of: fcg
    app.kubernetes.io/component: api-gateway
    app.kubernetes.io/version: "3.9.5"
data:
  kong.yml: |
HEADER
  sed 's/^/    /; s/^    $//' "$SRC"
} > "$tmp"

hash="$(sha "$SRC")"
sed "s/\(fcg.dev\/kong-config-sha256: \)\"[^\"]*\"/\1\"$hash\"/" "$DEPLOY" > "$tmp.deploy"

if [[ "$CHECK" == "--check" ]]; then
  cmp -s "$tmp" "$CM" && ok "ConfigMap sincronizado com kong/kong.yml" \
    || bad "k8s/70-kong-02-declarative-config.yaml divergente de kong/kong.yml (rode ./scripts/kong-sync-config.sh)"
  cmp -s "$tmp.deploy" "$DEPLOY" && ok "anotação fcg.dev/kong-config-sha256 atualizada" \
    || bad "hash da config no Deployment desatualizado (rode ./scripts/kong-sync-config.sh)"
else
  cp "$tmp" "$CM"; cp "$tmp.deploy" "$DEPLOY"
  ok "gerado ${CM#$ORCH/} e anotado o Deployment com sha256=${hash:0:12}…"
fi

# --- 4. validação com o próprio Kong -------------------------------------------------------------------
if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  if docker run --rm -e KONG_DATABASE=off -v "$SRC:/kong.yml:ro" "$KONG_IMAGE" kong config parse /kong.yml >/dev/null 2>"$tmp"; then
    ok "kong config parse: sintaxe e esquema válidos ($KONG_IMAGE)"
  else
    bad "kong config parse falhou:"; cat "$tmp" >&2
  fi
else
  echo "ℹ Docker indisponível: pulando 'kong config parse'"
fi

exit $status
