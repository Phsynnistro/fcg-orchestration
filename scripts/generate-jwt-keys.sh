#!/usr/bin/env bash
# Gera um novo par RSA-2048 para assinatura de JWT (RS256).
#  - JWT_PRIVATE_KEY → PKCS#8 DER em Base64 (uma linha) — vai SÓ para o UsersAPI (.env / Secret)
#  - JWT_PUBLIC_KEY  → apenas informativo: os outros serviços obtêm a pública via JWKS automaticamente
set -euo pipefail
tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
# "-outform DER" no genpkey gera RSA no formato TRADICIONAL (PKCS#1, começa com "MIIEo...") em várias versões do
# OpenSSL, e o UsersAPI usa ImportPkcs8PrivateKey → "ASN1 corrupted data" no login (HTTP 500).
# O "openssl pkcs8 -topk8" garante PKCS#8 (começa com "MIIEv...").
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 2>/dev/null \
  | openssl pkcs8 -topk8 -nocrypt -outform DER -out "$tmp"
echo "JWT_PRIVATE_KEY=$(base64 -w0 "$tmp" 2>/dev/null || base64 -i "$tmp" | tr -d '\n')"
echo "# JWT_PUBLIC_KEY (referência)=$(openssl pkey -inform DER -in "$tmp" -pubout -outform DER | base64 | tr -d '\n')"
echo
echo "# Chave pública em PEM para o API Gateway (kong/kong.yml → consumers[].jwt_secrets[].rsa_public_key):"
openssl pkey -inform DER -in "$tmp" -pubout
echo
echo "# Atualize: .env (JWT_PRIVATE_KEY) e fcg-users-api/k8s/02-secrets.yaml (Jwt__PrivateKey)."
echo "# Depois: cole a PEM acima em kong/kong.yml e rode ./scripts/kong-sync-config.sh (ADR-0014)."
echo "# Tokens emitidos com a chave antiga deixam de ser aceitos (kid diferente)."
