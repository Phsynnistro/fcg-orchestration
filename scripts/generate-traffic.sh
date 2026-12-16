#!/usr/bin/env bash
# =============================================================================
#  Gera tráfego VARIADO nas APIs para o dashboard do Grafana ter o que mostrar na demo (Fase 3).
#
#    ./scripts/generate-traffic.sh            # 2 minutos (padrão)
#    DURATION=300 ./scripts/generate-traffic.sh
#
#  Mistura proposital de status codes: 200 (catálogo, jogo, avaliações), 404 (jogo inexistente),
#  401 (biblioteca sem token) e 400 de cadastro incompleto. Para ver 5xx no painel de erros, derrube
#  um banco durante a execução (ex.: docker compose stop catalog-db) e suba de novo em seguida.
#  Funciona com docker compose e com o port-forward do Kubernetes (mesmas portas).
# =============================================================================
set -euo pipefail
USERS="${USERS_URL:-http://127.0.0.1:8000}"
CATALOG="${CATALOG_URL:-http://127.0.0.1:8000}"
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
  # Falha de validação na UsersAPI. Sem tentativas de login.
  if (( n % 6 == 0 )); then
    curl -s -o /dev/null -X POST "$USERS/api/users" -H 'Content-Type: application/json' -d '{}'
  fi
  n=$((n + 1)); (( n % 20 == 0 )) && echo "  $n ciclos..."
  sleep 1.6
done
echo "✔ $n ciclos concluídos. Abra o Grafana: http://localhost:3000 (admin / fcg_dev_pwd)"
