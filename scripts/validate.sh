#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

kustomize build clusters/homelab/apps | yq 'select(.sops == null)' | kubeconform -strict -summary -ignore-missing-schemas
kustomize build clusters/homelab >/dev/null
