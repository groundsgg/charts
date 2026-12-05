#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output_dir="$(mktemp -d)"
trap 'rm -rf "${output_dir}"' EXIT
helm template default "${repo_root}/charts/grounds-service" > "${output_dir}/default.yaml"
helm template discord "${repo_root}/charts/grounds-service" \
  --set deployment.replicaCount=1 \
  --set deployment.strategy.type=Recreate > "${output_dir}/recreate.yaml"
yq -e 'select(.kind == "Deployment") | .spec | has("strategy") | not' "${output_dir}/default.yaml" >/dev/null
yq -e 'select(.kind == "Deployment") | .spec.strategy.type == "Recreate"' "${output_dir}/recreate.yaml" >/dev/null
yq -e 'select(.kind == "Deployment") | .spec.replicas == 1' "${output_dir}/recreate.yaml" >/dev/null
