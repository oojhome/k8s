#!/usr/bin/env bash
set -euo pipefail

default_source_root='@SOURCE_ROOT@'
default_schema_location='@KUBECONFORM_SCHEMA_LOCATION@'
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

if (($# > 1)); then
  echo "usage: validate [repo-root]" >&2
  exit 2
fi

if (($# == 1)); then
  cd "$1"
elif [[ -n "${VALIDATE_ROOT:-}" ]]; then
  cd "$VALIDATE_ROOT"
elif [[ -f flake.nix && -f .sops.yaml && -f renovate.json && -d clusters/homelab/apps ]]; then
  :
elif [[ -f "$script_dir/../flake.nix" && -f "$script_dir/../.sops.yaml" ]]; then
  cd "$script_dir/.."
elif [[ -f "$default_source_root/flake.nix" ]]; then
  cd "$default_source_root"
else
  echo "cannot locate repository root; run from the repo root or pass a repo root argument" >&2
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
schema_filter='select(.kind != "Bucket" and .kind != "CustomResourceDefinition" and .kind != "ExternalArtifact" and .kind != "GitRepository" and .kind != "HelmChart" and .kind != "HelmRepository" and .kind != "Kustomization" and .kind != "OCIRepository")'
failed=0
declare -A app_dirs=()
declare -A namespace_names=()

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
def envelope:
  matches("^ENC\\[AES256_GCM,data:[A-Za-z0-9+/=]*,iv:[A-Za-z0-9+/=]+,tag:[A-Za-z0-9+/=]+,type:str\\]$");
def age_recipient:
  matches("^age1[qpzry9x8gf2tvdw0s3jn54khce6mua7l]{58}$");
def age_enc_ok:
  if type != "string" then false
  else
    (split("\n") | map(sub("\r$"; "")) | map(select(length > 0))) as $lines |
    ($lines | length) >= 3 and
    $lines[0] == "-----BEGIN AGE ENCRYPTED FILE-----" and
    $lines[-1] == "-----END AGE ENCRYPTED FILE-----" and
    (($lines[1:-1] | length) > 0) and
    all($lines[1:-1][]; test("^[A-Za-z0-9+/=]+={0,2}$")) and
    (($lines[1:-1] | join("")) as $b64 |
      (($b64 | length) % 4 == 0) and
      ((try ($b64 | @base64d) catch "") as $decoded |
        ($decoded | startswith("age-encryption.org/v1\n")) and
        ($decoded | test("\n-> X25519 [A-Za-z0-9+/=]+\n")) and
        ($decoded | contains("\n--- "))
      )
    )
  end;
def version_string:
  matches("^[0-9]+\\.[0-9]+\\.[0-9]+([-+][A-Za-z0-9.-]+)?$");
def timestamp_string:
  matches("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$");
def valid_age:
  if type == "array" then
    if length > 0 then
      all(.[]; if type == "object" then
        (.recipient | age_recipient) and (.enc | age_enc_ok)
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
def explicit_namespace:
  if (.metadata | type) == "object" then
    if (.metadata.namespace | type) == "string" then .metadata.namespace else "" end
  else "" end;
def has_expected_namespace($expected):
  ($expected | nonempty_string) and (explicit_namespace == $expected);
def metadata_name:
  if (.metadata | type) == "object" then
    if (.metadata.name | type) == "string" then .metadata.name else "" end
  else "" end;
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
       (($d | has_expected_namespace($app_ns)) | not) then
      "\(doc_label($file; $d; $i)): namespaced resource requires metadata.namespace == \"\($app_ns)\""
    else empty end
  ),
  (
    if ($scope == "apps") and $d.kind == "Namespace" and
       (($d | metadata_name) != $app_ns) then
      "\(doc_label($file; $d; $i)): Namespace metadata.name must match app directory \"\($app_ns)\""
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
  app_name=""
  if [[ "$file" == clusters/homelab/apps/* ]]; then
    scope="apps"
    rel="${file#clusters/homelab/apps/}"
    if [[ "$rel" != */* ]]; then
      echo "application manifests must live in an app directory: $file" >&2
      failed=1
      continue
    fi
    app_name="${rel%%/*}"
  fi

  if ! yq eval-all -o=json '[.]' "$file" > "$docs_json"; then
    echo "failed to parse documents: $file" >&2
    failed=1
    continue
  fi

  if ! doc_errors=$(jq -r \
    --arg file "$file" \
    --arg scope "$scope" \
    --arg app_ns "$app_name" \
    --argjson cluster_kinds "$cluster_scoped_kinds" \
    "$jq_checks" "$docs_json"); then
    echo "failed to inspect documents: $file" >&2
    failed=1
  elif [[ -n "$doc_errors" ]]; then
    printf '%s\n' "$doc_errors" >&2
    failed=1
  fi

  if ! age_recipients=$(jq -r \
    '.[] | select(type == "object" and (.sops | type) == "object" and (.sops.age | type) == "array") | .sops.age[] | select(type == "object") | .recipient // empty' \
    "$docs_json"); then
    echo "failed to inspect SOPS age recipients: $file" >&2
    failed=1
  else
    while IFS= read -r recipient; do
      if [[ -z "$recipient" ]]; then
        continue
      fi
      if ! age -r "$recipient" -o /dev/null < /dev/null 2>/dev/null; then
        echo "$file: invalid SOPS age recipient: $recipient" >&2
        failed=1
      fi
    done <<< "$age_recipients"
  fi

  if [[ "$scope" == "apps" ]]; then
    app_dirs["$app_name"]=1
    while IFS= read -r namespace_name; do
      if [[ -n "$namespace_name" ]]; then
        namespace_names["$namespace_name"]=1
      fi
    done < <(jq -r \
      '.[] | select(type == "object" and .kind == "Namespace" and (.metadata | type) == "object") | .metadata.name // empty' \
      "$docs_json")
  fi

  printf -- '---\n' >> "$schema_docs"
  if ! yq eval-all "del(.sops) | ${schema_filter}" "$file" >> "$schema_docs"; then
    echo "failed to strip sops metadata: $file" >&2
    failed=1
  fi
done

for app in "${!app_dirs[@]}"; do
  if [[ -z "${namespace_names[$app]:-}" ]]; then
    echo "missing Namespace manifest for app directory: clusters/homelab/apps/$app" >&2
    failed=1
  fi
done

# Schema validation is strict. Only the explicitly filtered kinds above (CRD
# definitions and Flux custom resources without upstream JSON schemas) are
# omitted; unknown kinds and typos fail instead of being silently skipped.
kubeconform_args=(-strict -summary)
schema_location="${KUBECONFORM_SCHEMA_LOCATION:-$default_schema_location}"
if [[ -n "$schema_location" && "$schema_location" != *'@'* ]]; then
  kubeconform_args+=(-schema-location "$schema_location")
fi
if ! kubeconform "${kubeconform_args[@]}" "$schema_docs"; then
  failed=1
fi

exit "$failed"
