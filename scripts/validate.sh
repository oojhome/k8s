#!/usr/bin/env bash
set -euo pipefail

default_source_root='@SOURCE_ROOT@'
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

if (($# > 1)); then
  echo "usage: validate [repo-root]" >&2
  exit 2
fi

if (($# == 1)); then
  cd "$1"
elif [[ -n "${VALIDATE_ROOT:-}" ]]; then
  cd "$VALIDATE_ROOT"
elif [[ -d clusters/homelab/apps && -f renovate.json ]]; then
  :
elif [[ -f "$script_dir/../flake.nix" ]]; then
  cd "$script_dir/.."
elif [[ -d "$default_source_root" ]]; then
  cd "$default_source_root"
else
  echo "cannot locate repository root" >&2
  exit 1
fi

shopt -s globstar nullglob

cluster_files=(clusters/**/*.yaml clusters/**/*.yml)
app_files=(clusters/homelab/apps/**/*.yaml clusters/homelab/apps/**/*.yml)
kustomization_files=(
  clusters/homelab/apps/**/kustomization.yaml
  clusters/homelab/apps/**/kustomization.yml
)
cluster_scoped_kinds='["Namespace","CustomResourceDefinition","ClusterRole","ClusterRoleBinding","StorageClass","PersistentVolume","IngressClass","PriorityClass"]'
failed=0

if ((${#app_files[@]} == 0)); then
  echo "no application manifests found under clusters/homelab/apps" >&2
  exit 1
fi

for file in "${kustomization_files[@]}"; do
  echo "kustomization file not allowed (use raw manifests): $file" >&2
  failed=1
done

if ! jq empty renovate.json; then
  echo "invalid JSON: renovate.json" >&2
  failed=1
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
schema_docs="$tmpdir/schema.yaml"
docs_json="$tmpdir/docs.json"
: > "$schema_docs"

# shellcheck disable=SC2016 # jq expressions intentionally use single quotes
jq_checks='
def nonempty_string:
  if type == "string" then length > 0 else false end;
def matches($re):
  if type == "string" then test($re) else false end;
def contains_text($s):
  if type == "string" then contains($s) else false end;
def envelope:
  matches("^ENC\\[AES256_GCM,data:[A-Za-z0-9+/=]*,iv:[A-Za-z0-9+/=]+,tag:[A-Za-z0-9+/=]+,type:str\\]$");
def age_recipient:
  matches("^age1[0-9a-z]+$");
def age_enc:
  nonempty_string and
  contains_text("-----BEGIN AGE ENCRYPTED FILE-----") and
  contains_text("-----END AGE ENCRYPTED FILE-----");
def version_string:
  matches("^[0-9]+\\.[0-9]+\\.[0-9]+([-+][A-Za-z0-9.-]+)?$");
def timestamp_string:
  matches("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$");
def valid_age:
  if type == "array" then
    if length > 0 then
      all(.[]; if type == "object" then
        (.recipient | age_recipient) and (.enc | age_enc)
      else false end)
    else false end
  else false end;
def encrypted_map:
  if type == "object" then
    all(to_entries[]; (.value | envelope))
  else false end;
def encrypted_payload:
  ([.data, .stringData] | map(if . == null then {} else . end)) as $maps |
  if all($maps[]; type == "object") then
    (($maps | map(length) | add) > 0) and all($maps[]; encrypted_map)
  else false end;
def sops_has_valid_metadata:
  if type != "object" then false
  else
    (.age | valid_age) and
    (.mac | envelope) and
    (.version | version_string) and
    (.lastmodified | timestamp_string) and
    (if has("encrypted_regex") then (.encrypted_regex | nonempty_string) else true end)
  end;
def has_sops:
  if type == "object" then has("sops") else false end;
def has_namespace:
  if (.metadata | type) == "object" then
    (.metadata.namespace | nonempty_string)
  else false end;
def doc_kind($d):
  if ($d.kind | type) == "string" then $d.kind else "unknown" end;
def doc_name($d):
  if ($d.metadata | type) == "object" then ($d.metadata.name // "unnamed") else "unnamed" end;
def doc_label($file; $d; $i):
  "\($file): document \($i + 1) (\(doc_kind($d)) \(doc_name($d)))";
. as $docs |
range(0; $docs | length) as $i |
$docs[$i] as $d |
if ($d | type) != "object" then
  "\($file): document \($i + 1) is not a mapping"
else
  (
    if $d.kind == "Secret" and (($d | has_sops) | not) then
      "\(doc_label($file; $d; $i)): Secret requires a top-level sops block"
    elif ($d | has_sops) then
      if ($d.sops | type) != "object" then
        "\(doc_label($file; $d; $i)): sops must be a mapping"
      elif ($d.sops.age | valid_age | not) then
        "\(doc_label($file; $d; $i)): sops.age must contain at least one valid encrypted age recipient"
      elif ($d.sops.mac | envelope | not) then
        "\(doc_label($file; $d; $i)): sops.mac must be a SOPS encrypted envelope"
      elif ($d.sops.version | version_string | not) then
        "\(doc_label($file; $d; $i)): sops.version must be present"
      elif ($d.sops.lastmodified | timestamp_string | not) then
        "\(doc_label($file; $d; $i)): sops.lastmodified must be an ISO-8601 UTC timestamp"
      elif (($d.sops | has("encrypted_regex")) and (($d.sops.encrypted_regex | nonempty_string) | not)) then
        "\(doc_label($file; $d; $i)): sops.encrypted_regex must be a non-empty string"
      elif ($d | encrypted_payload | not) then
        "\(doc_label($file; $d; $i)): encrypted data/stringData must contain at least one SOPS encrypted envelope and no plaintext values"
      else empty end
    else empty end
  ),
  (
    if ($scope == "apps") and ($d.kind | type) == "string" and
       (($cluster_kinds | index($d.kind)) == null) and
       ($d | has_namespace | not) then
      "\(doc_label($file; $d; $i)): namespaced resource requires explicit metadata.namespace"
    else empty end
  )
end
'

for file in "${cluster_files[@]}"; do
  if ! yq eval-all '.' "$file" >/dev/null; then
    echo "invalid YAML syntax: $file" >&2
    failed=1
    continue
  fi

  scope="cluster"
  if [[ "$file" == clusters/homelab/apps/* ]]; then
    scope="apps"
  fi

  if ! yq eval-all -o=json '[.]' "$file" > "$docs_json"; then
    echo "failed to parse documents: $file" >&2
    failed=1
    continue
  fi

  if ! doc_errors=$(jq -r \
    --arg file "$file" \
    --arg scope "$scope" \
    --argjson cluster_kinds "$cluster_scoped_kinds" \
    "$jq_checks" "$docs_json"); then
    echo "failed to inspect documents: $file" >&2
    failed=1
  elif [[ -n "$doc_errors" ]]; then
    printf '%s\n' "$doc_errors" >&2
    failed=1
  fi

  printf -- '---\n' >> "$schema_docs"
  if ! yq eval-all 'del(.sops)' "$file" >> "$schema_docs"; then
    echo "failed to strip sops metadata: $file" >&2
    failed=1
  fi
done

# Keep -ignore-missing-schemas intentionally: all built-in Kubernetes resources
# are schema-validated strictly, while only kinds missing from the upstream
# schema store (Flux CRs and CRD definitions) are skipped.
kubeconform_args=(-strict -summary -ignore-missing-schemas)
if [[ -n "${KUBECONFORM_SCHEMA_LOCATION:-}" ]]; then
  kubeconform_args+=(-schema-location "$KUBECONFORM_SCHEMA_LOCATION")
fi
if ! kubeconform "${kubeconform_args[@]}" "$schema_docs"; then
  failed=1
fi

exit "$failed"
