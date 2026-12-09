#!/usr/bin/env bash
# =============================================================================
#  Gera tráfego VARIADO nas APIs para o dashboard do Grafana ter o que mostrar na demo (Fase 3).
#
#    ./scripts/generate-traffic.sh            # 2 minutos (padrão)
#    DURATION=300 ./scripts/generate-traffic.sh
#
#  Mistura proposital de status codes: 200 (catálogo, jogo, avaliações), 404 (jogo inexistente),
#  401 (biblioteca sem token) e 401 de login com senha errada. Para ver 5xx no painel de erros, derrube
#  um banco durante a execução (ex.: docker compose stop catalog-db) e suba de novo em seguida.
#  Funciona com docker compose e com o port-forward do Kubernetes (mesmas portas).
# =============================================================================
set -euo pipefail
USERS="${USERS_URL:-http://localhost:5001}"
CATALOG="${CATALOG_URL:-http://localhost:5002}"
DURATION="${DURATION:-120}"

command -v jq >/dev/null || { echo "✖ jq não encontrado"; exit 1; }
GAMES=($(curl -fsS "$CATALOG/api/games?pageSize=50" | jq -r '.items[].id'))
[[ ${#GAMES[@]} -gt 0 ]] || { echo "✖ catálogo vazio ou CatalogAPI fora do ar"; exit 1; }

echo "Gerando tráfego por ${DURATION}s em $CATALOG e $USERS (Ctrl+C para parar)..."
end=$((SECONDS + DURATION)); n=0
while (( SECONDS < end )); do
  game="${GAMES[$((RANDOM % ${#GAMES[@]}))]}"
  curl -s -o /dev/null "$CATALOG/api/games?page=$((RANDOM % 3 + 1))"          # 200 (cache da listagem)
  curl -s -o /dev/null "$CATALOG/api/games/$game"                             # 200 (cache do jogo)
  curl -s -o /dev/null "$CATALOG/api/games/$game/reviews/summary"             # 200 (agregação Mongo + cache)
  curl -s -o /dev/null "$CATALOG/api/games/$game/reviews"                     # 200 (Mongo)
  curl -s -o /dev/null "$CATALOG/api/games/00000000-0000-0000-0000-000000000000" # 404
  curl -s -o /dev/null "$CATALOG/api/library"                                 # 401 (sem token)
  curl -s -o /dev/null "$USERS/.well-known/jwks.json"                         # 200
  if (( RANDOM % 4 == 0 )); then                                              # 401 (senha errada; rate limit pode dar 429)
    curl -s -o /dev/null -X POST "$USERS/api/auth/login" -H 'Content-Type: application/json' \
      -d '{"email":"ninguem@fcg.local","password":"Errada@123"}'
  fi
  n=$((n + 1)); (( n % 20 == 0 )) && echo "  $n ciclos..."
  sleep 0.2
done
echo "✔ $n ciclos concluídos. Abra o Grafana: http://localhost:3000 (admin / fcg_dev_pwd)"
