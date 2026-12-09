#!/usr/bin/env bash
# =============================================================================
#  Gera os ConfigMaps do Grafana no Kubernetes a partir dos arquivos de monitoring/grafana/.
#
#  Fonte da verdade: monitoring/grafana/ (o docker compose monta esses arquivos direto).
#  No Kubernetes, o mesmo conteúdo precisa estar em ConfigMaps (kubectl apply -f . não lê arquivos soltos).
#
#    ./scripts/monitoring-sync-dashboards.sh           # gera k8s/61-grafana-02-provisioning.yaml e 61-grafana-03-dashboards.yaml
#    ./scripts/monitoring-sync-dashboards.sh --check   # só verifica divergência (exit 1 se houver) — use no CI
# =============================================================================
set -euo pipefail
ORCH="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ORCH/monitoring/grafana"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

labels() {
  cat <<'YAML'
  labels:
    app.kubernetes.io/name: grafana
    app.kubernetes.io/part-of: fcg
    app.kubernetes.io/component: observability
YAML
}

# Inclui um arquivo como valor de uma chave do ConfigMap (bloco literal "|", indentado em 4 espaços).
embed() { echo "  $1: |"; sed 's/^/    /' "$2"; }

{
  echo "# GERADO por scripts/monitoring-sync-dashboards.sh a partir de monitoring/grafana/provisioning — não edite à mão."
  echo "apiVersion: v1"; echo "kind: ConfigMap"; echo "metadata:"; echo "  name: grafana-provisioning"; echo "  namespace: fcg"; labels
  echo "data:"
  embed "datasources.yml" "$SRC/provisioning/datasources/prometheus.yml"
  embed "dashboards.yml" "$SRC/provisioning/dashboards/fcg.yml"
} > "$tmp/61-grafana-02-provisioning.yaml"

{
  echo "# GERADO por scripts/monitoring-sync-dashboards.sh a partir de monitoring/grafana/dashboards — não edite à mão."
  echo "apiVersion: v1"; echo "kind: ConfigMap"; echo "metadata:"; echo "  name: grafana-dashboards"; echo "  namespace: fcg"; labels
  echo "data:"
  for f in "$SRC"/dashboards/*.json; do embed "$(basename "$f")" "$f"; done
} > "$tmp/61-grafana-03-dashboards.yaml"

if [[ "${1:-}" == "--check" ]]; then
  status=0
  for f in "$tmp"/*.yaml; do cmp -s "$f" "$ORCH/k8s/$(basename "$f")" || { echo "✖ divergente: k8s/$(basename "$f")"; status=1; }; done
  [[ $status -eq 0 ]] && echo "✔ ConfigMaps do Grafana sincronizados"
  exit $status
fi

cp "$tmp"/*.yaml "$ORCH/k8s/"
echo "✔ ConfigMaps do Grafana gerados em k8s/"
