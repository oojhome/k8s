#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [[ -f "$script_dir/../flake.nix" ]]; then
  cd "$script_dir/.."
fi

shopt -s globstar nullglob

app_files=(clusters/homelab/apps/**/*.yaml clusters/homelab/apps/**/*.yml)
flux_files=(clusters/homelab/flux-system/*.yaml clusters/homelab/flux-system/*.yml)
failed=0

if ((${#app_files[@]} == 0)); then
  echo "no application manifests found under clusters/homelab/apps" >&2
  exit 1
fi

for file in "${app_files[@]}" "${flux_files[@]}"; do
  if ! yq eval '.' "$file" >/dev/null; then
    echo "invalid YAML syntax: $file" >&2
    failed=1
  fi
done

if ! jq empty renovate.json; then
  echo "invalid JSON: renovate.json" >&2
  failed=1
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
plain_docs="$tmpdir/plain.yaml"
: > "$plain_docs"

for file in "${app_files[@]}"; do
  if ! missing_sops=$(yq eval \
    'select(.kind == "Secret" and (has("sops") | not)) | .metadata.name // "unnamed"' \
    "$file"); then
    failed=1
    continue
  fi

  if [[ -n "$missing_sops" ]]; then
    while IFS= read -r name; do
      echo "Secret without top-level sops block: $file ($name)" >&2
    done <<< "$missing_sops"
    failed=1
  fi

  printf -- '---\n' >> "$plain_docs"
  if ! yq eval 'select(.sops == null)' "$file" >> "$plain_docs"; then
    failed=1
  fi
done

# Keep -ignore-missing-schemas intentionally: CRDs and cluster-specific resources
# may not exist in the upstream schema store, so only known schema violations fail.
if ! kubeconform -strict -summary -ignore-missing-schemas "$plain_docs"; then
  failed=1
fi

exit "$failed"
