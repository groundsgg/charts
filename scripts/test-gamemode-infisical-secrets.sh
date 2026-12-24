#!/usr/bin/env bash
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
chart="$repo_root/charts/grounds-gamemode"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cat >"$scratch/secrets.yaml" <<'YAML'
infisical:
  hostAPI: https://infisical.example/api
  projectSlug: example-project
  envSlug: prod
infisicalSecrets:
  - name: game-api-token
    secretsPath: /apps/stage/game
    data:
      token: "{{ .API_TOKEN.Value }}"
YAML
fleet=(--set agones.enabled=true --set kind=lobby)
for backing in deployment fleet; do
  if [ "$backing" = fleet ]; then args=("${fleet[@]}"); else args=(); fi
  helm template game "$chart" --namespace stage ${args[@]+"${args[@]}"} >"$scratch/before.yaml"
  helm template game "$chart" --namespace stage ${args[@]+"${args[@]}"} -f "$scratch/secrets.yaml" >"$scratch/after.yaml"
  # Everything but the InfisicalSecret is unchanged ...
  yq -N -o=json '.' "$scratch/before.yaml" | jq -sS '.' >"$scratch/expected.json"
  yq -N -o=json 'select(.kind != "InfisicalSecret")' "$scratch/after.yaml" | jq -sS '.' >"$scratch/actual.json"
  diff -u "$scratch/expected.json" "$scratch/actual.json"
  # ... and the InfisicalSecret is exactly this: the shape a game satellite's
  # admission policy accepts from Argo, with template metadata so the operator
  # does not copy Argo's tracking annotation onto the Secret.
  yq -N -o=json 'select(.kind == "InfisicalSecret") | del(.metadata.labels)' "$scratch/after.yaml" | jq -sS '.' >"$scratch/actual.json"
  jq -S . >"$scratch/expected.json" <<'JSON'
[
  {
    "apiVersion": "secrets.infisical.com/v1alpha1",
    "kind": "InfisicalSecret",
    "metadata": {"name": "game-api-token"},
    "spec": {
      "hostAPI": "https://infisical.example/api",
      "resyncInterval": 30,
      "authentication": {"universalAuth": {
        "secretsScope": {"projectSlug": "example-project", "envSlug": "prod", "secretsPath": "/apps/stage/game"},
        "credentialsRef": {"secretName": "universal-auth-credentials", "secretNamespace": "infisical-operator"}
      }},
      "managedSecretReference": {
        "secretName": "game-api-token", "secretNamespace": "stage", "secretType": "Opaque", "creationPolicy": "Owner",
        "template": {
          "metadata": {"labels": {"grounds/component": "gamemode", "grounds/infisical-secret": "game-api-token"}},
          "data": {"token": "{{ .API_TOKEN.Value }}"}
        }
      }
    }
  }
]
JSON
  diff -u "$scratch/expected.json" "$scratch/actual.json"
  # enabled=false switches it off too.
  helm template game "$chart" --namespace stage ${args[@]+"${args[@]}"} -f "$scratch/secrets.yaml" --set enabled=false >"$scratch/disabled.yaml"
  if grep -q '[^[:space:]]' "$scratch/disabled.yaml"; then
    printf '%s\n' "Expected enabled=false to render no InfisicalSecret ($backing)." >&2
    exit 1
  fi
done
# Missing pieces fail loudly instead of rendering a CR the operator would
# accept with an empty value.
expect_error() {
  local message="$1"; shift
  if helm template game "$chart" --namespace stage "$@" >/dev/null 2>"$scratch/error"; then
    printf 'Expected the render to fail with: %s\n' "$message" >&2
    exit 1
  fi
  grep -Fq "$message" "$scratch/error"
}
expect_error 'infisical.hostAPI is required' --set 'infisicalSecrets[0].name=x' --set 'infisicalSecrets[0].secretsPath=/apps/stage/x' --set 'infisicalSecrets[0].data.k=v'
expect_error 'infisicalSecrets[].secretsPath is required' -f "$scratch/secrets.yaml" --set 'infisicalSecrets[0].secretsPath=null'
expect_error 'infisicalSecrets[].data is required' -f "$scratch/secrets.yaml" --set 'infisicalSecrets[0].data=null'
printf '%s\n' 'infisicalSecrets: renders the declared InfisicalSecret with template metadata, changes nothing else, respects enabled, rejects missing pieces.'
