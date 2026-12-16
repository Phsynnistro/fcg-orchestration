#!/usr/bin/env bash
# Laboratório descartável. Usa somente a conta sintética criada pelo teste.
set -euo pipefail
out="${1:-evidencias}"
mkdir -p "$out"
k() { kubectl -n fcg "$@"; }
[[ "$(kubectl config current-context)" == kind-fcg ]] || exit 2
for d in grafana prometheus loki alloy catalog-mongo catalog-redis; do
  k rollout status deployment/"$d" --timeout=180s
done
k get svc > "$out/services.txt"
k get scaledobject > "$out/keda.txt"
k port-forward svc/grafana 3000:3000 > /dev/null & graf=$!
trap 'kill "$graf" 2>/dev/null || true' EXIT
curl -fsS --retry 20 --retry-all-errors --retry-delay 2 http://127.0.0.1:3000/api/health
curl -fsS --retry 20 --retry-all-errors --retry-delay 2 http://127.0.0.1:8000/api/games > /dev/null
# Inclui amostras antes e depois do evento para verificar a escala zero.
amostra() {
  date -u +%T
  k get deploy notifications-function --no-headers
}
# Registra o estado de repouso antes de iniciar a compra.
kubectl -n fcg wait --for=jsonpath='{.spec.replicas}'=0 deployment/notifications-function --timeout=120s
amostra > "$out/replicas.txt"
(
  for n in $(seq 1 35); do
    sleep 4
    amostra
  done
) >> "$out/replicas.txt" & scale=$!
# Não reutiliza uma transação concluída por uma execução anterior.
: > "$out/http.json"
EVIDENCIA="$out/http.json" TRAFEGO=1 MANTER_AVALIACAO=1 node scripts/fase3.mjs > "$out/fluxo.txt" & flow=$!
for i in $(seq 1 60); do
  if test -f "$out/http.json" && jq -e .fim "$out/http.json" >/dev/null; then break; fi
  if ! kill -0 "$flow" 2>/dev/null; then cat "$out/fluxo.txt"; wait "$flow"; fi
  sleep 2
done
cat "$out/fluxo.txt"
# Só consulta o documento escrito por esta sessão e a chave do mesmo jogo.
uuid() {
  jq -er "$1" "$out/http.json" | grep -Ex '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}'
}
game=$(uuid '.jogo.id')
review=$(uuid '.avaliacao')
k exec deploy/catalog-mongo -- env GAME_ID="$game" REVIEW_ID="$review" sh -c '
  mongosh --quiet -u "$MONGO_APP_USERNAME" -p "$MONGO_APP_PASSWORD" \
    --authenticationDatabase "$MONGO_APP_DATABASE" "$MONGO_APP_DATABASE" \
    --eval "db.game_reviews.find({_id:UUID(process.env.REVIEW_ID), gameId:UUID(process.env.GAME_ID)}, {_id:1, rating:1, tags:1, hoursPlayed:1, gameId:1}).toArray()"
' | tee "$out/mongo.txt"
key="fcg:catalog:review-summary:$(echo "$game" | tr -d '-')"
{
  echo "$key"
  k exec deploy/catalog-redis -- sh -c 'export REDISCLI_AUTH="$REDIS_PASSWORD"; redis-cli --raw ttl "$1"' sh "$key"
} | tee "$out/redis.txt"
node scripts/evidencias.cjs "$out"
wait "$flow"
wait "$scale"
node scripts/validacao/escala.cjs "$out/replicas.txt"
node scripts/validacao/persistencia.cjs "$out"
