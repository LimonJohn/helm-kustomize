#!/usr/bin/env bash
set -euo pipefail

: "${API_HOST:?Set API_HOST without a port, for example API_HOST=https://do11.example.com}"

command -v newman >/dev/null 2>&1 || { echo "newman not found in PATH" >&2; exit 1; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

newman run "$ROOT/src/application_tests.postman_collection.json" \
  --env-var "API_HOST=${API_HOST}" \
  --env-var "USERS_PORT=${USERS_PORT:-8081}" \
  --env-var "GATEWAY_PORT=${GATEWAY_PORT:-8087}" \
  --env-var "HOTEL_UID=${HOTEL_UID:-9d05ba36-bf8d-11eb-8529-0242ac130003}" \
  --env-var "BASIC=${BASIC:-Basic VXNlcjpxd2VydHk=}"
