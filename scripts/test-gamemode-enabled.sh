#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
chart="$repo_root/charts/grounds-gamemode"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
# Together the two backings render every template the chart has.
deployment=(--set persistence.enabled=true --set serviceAccount.create=true --set permissions.enabled=true --set permissions.serviceUrl=http://permissions.invalid --set groundsToken.enabled=true)
fleet=(--set agones.enabled=true --set agones.fleet.autoscaler.enabled=true --set kind=lobby --set permissions.enabled=true --set permissions.serviceUrl=http://permissions.invalid --set groundsToken.enabled=true --set voice.enabled=true --set moderation.backendPolicy.enabled=true --set global.environment=stage --set global.region=de-nbg1 --set global.domain=grnds.io)
for backing in deployment fleet; do
  declare -n args="$backing"
  helm template game "$chart" --namespace stage "${args[@]}" >"$scratch/default.yaml"
  helm template game "$chart" --namespace stage "${args[@]}" --set enabled=true >"$scratch/enabled.yaml"
  diff -u "$scratch/default.yaml" "$scratch/enabled.yaml"
  helm template game "$chart" --namespace stage "${args[@]}" --set enabled=false >"$scratch/disabled.yaml"
  if grep -q '[^[:space:]]' "$scratch/disabled.yaml"; then
    cat "$scratch/disabled.yaml" >&2
    printf '%s\n' "Expected enabled=false to render no resources ($backing)." >&2
    exit 1
  fi
done
printf '%s\n' 'enabled: true is the default and enabled: false renders no resources, for Deployment and Fleet.'
