#!/usr/bin/env bash
# Clona os repositórios de microsserviço e a função de notificações AO LADO deste (o compose e os scripts dependem desse layout).
#   GITHUB_OWNER=meu-usuario ./scripts/clone-repos.sh
set -euo pipefail
OWNER="${GITHUB_OWNER:-Phsynnistro}"
REF="${FCG_REF:-entrega-fase3-fiap}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
for repo in fcg-users-api fcg-catalog-api fcg-payments-api fcg-notifications-function; do
  if [[ -d "$ROOT/$repo/.git" ]]; then
    echo "$repo já existe. Confira a revisão com git -C $ROOT/$repo status -sb"
  else
    git clone --branch "$REF" "https://github.com/$OWNER/$repo.git" "$ROOT/$repo"
  fi
done
