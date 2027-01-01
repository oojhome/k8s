# k8s

Kubernetes desired-state manifests for the `oojhome` homelab k3s cluster, reconciled by Flux CD.

- `clusters/homelab/flux-system/`: pinned Flux install (`gotk-components.yaml`, generated with `flux install --export --components=source-controller,kustomize-controller`; the Flux version is recorded in the header comments) and sync objects. Applied declaratively by `gitops` through k3s manifest auto-apply: `services.k3s.manifests` installs `00-gotk-components.yaml` and `02-gotk-sync.yaml` from the flake-locked `k8s` input, and the sops template output is symlinked as `01-sops-age.yaml`. Flux does not manage this directory. Only the source and kustomize controllers are installed; Helm and notification controllers are unused and intentionally omitted.
- `clusters/homelab/apps/`: plain Kubernetes manifests (currently `hello`), reconciled by Flux. The Flux Kustomization reconciles `./clusters/homelab/apps` recursively, so Flux never touches `flux-system/`.
- Kubernetes secrets are SOPS/age encrypted and decrypted by Flux using the `flux-system/sops-age` Secret; plaintext secrets never belong here.

## Manifest conventions

This repository uses raw Kubernetes manifests, not Kustomize. There are no `kustomization.yaml` files; validation fails if any are added under `clusters/homelab/apps`.

Every YAML file under `clusters/homelab/apps` is automatically applied by Flux. There is no file list and no registration step, so do not put scratch or backup manifests there. The Flux Kustomization uses `prune: true`, so deleting a manifest from Git deletes the corresponding live object. It has no `wait` or `healthChecks`, so a `Ready` Flux Kustomization means the desired objects were applied, not that workloads are healthy or rolled out; use `kubectl rollout status` to check workload health.

To add an application, create a directory under `clusters/homelab/apps/<app>/` following the `hello` layout (`namespace.yaml`, `deployment.yaml`, `service.yaml`, and so on). Each app directory must contain a `Namespace` manifest whose `metadata.name` equals `<app>`, and every namespaced resource in that directory must set `metadata.namespace` to that same `<app>` value. Cluster-scoped resources may omit `metadata.namespace`; the allowed kinds are `Namespace`, `CustomResourceDefinition`, `ClusterRole`, `ClusterRoleBinding`, `StorageClass`, `PersistentVolume`, `IngressClass`, and `PriorityClass`. Manifests must live inside an app directory, not directly under `clusters/homelab/apps/`.

## Validation

Run `nix run .#validate` before opening a PR. When run from the repository root it validates the current working tree, including untracked files. From any other directory it validates the flake source snapshot baked into the package; pass an explicit root argument (`nix run .#validate -- /path/to/repo`) to validate another checkout. `nix flake check` copies the git-filtered flake source and runs the same validator, so `git add` new or deleted files before running it (untracked manifests are not in the flake source).

Both `nix flake check` and `nix run .#validate` use the same pinned offline kubeconform schemas. Add the schema file and hash in `flake.nix` when introducing a built-in kind not already pinned.

Validation checks every YAML file under `clusters/`, including `flux-system`:

- YAML syntax is parsed for all documents.
- `Secret` documents in any cluster path must have a valid top-level `sops` block. Validation checks valid age recipients (format, length, and checksum), base64-valid age ciphertext with the age header and X25519 stanza, `mac`, `version`, `lastmodified`, and encrypted `data`/`stringData` envelopes; plaintext values, placeholders, and empty or malformed `sops` metadata fail.
- Documents are schema-validated strictly with kubeconform after stripping only the top-level `sops` block, so encrypted string values remain strings and are still schema-checked. CRD definitions and Flux custom resource kinds are removed by an explicit kind allowlist before kubeconform because they have no upstream JSON schemas; all other kinds are validated without `-ignore-missing-schemas`, so unknown kinds and typos fail.
- `kustomization.yaml`/`.yml` files under `clusters/homelab/apps` fail.
- App namespace rules fail when a namespaced resource's namespace differs from its app directory, or when the required `Namespace` manifest is missing.
- `renovate.json` is validated with jq.

## Flux bootstrap and upgrades

`oojhome/gitops` pins this repository as a non-flake flake input. `gitops` declares k3s auto-applied manifests: `services.k3s.manifests` installs `00-gotk-components.yaml` and `02-gotk-sync.yaml` from the flake-locked `k8s` input, and a systemd tmpfiles symlink exposes the sops template output as `01-sops-age.yaml` in the k3s server manifests directory. k3s applies these manifests directly; Flux only reconciles `clusters/homelab/apps`, so the host owns `flux-system` and there is no dual ownership.

To upgrade Flux, regenerate `gotk-components.yaml` in this repo with the target Flux version and component list, merge it, then bump the `k8s` input in `gitops` (`nix flake update k8s`) and merge that change. `comin` on `kube-1` applies the updated `gitops` generation, and k3s manifest auto-apply updates the Flux manifests. No manual host switch is needed. Update both the version and `--components` when regenerating, and verify the `# Flux Version:` and `# Components:` header comments in the generated file. Editing app manifests only requires merging to `main`; Flux picks them up within a minute.

```sh
FLUX_VERSION="${FLUX_VERSION:?set target Flux release, for example v2.10.2}"
nix develop --command flux install --export --version="$FLUX_VERSION" --components=source-controller,kustomize-controller > clusters/homelab/flux-system/gotk-components.yaml
```

### Trimming Flux controllers

Applying a smaller `gotk-components.yaml` does not delete resources that are no longer present. The current `gitops` declarative k3s manifests do not prune removed resources, so after trimming or removing controllers, delete the old resources manually (or add explicit pruning in `gitops`). For the trim from the full install to source and kustomize controllers, the old Helm and notification controller resources are:

```sh
kubectl --kubeconfig ~/.kube/homelab.yaml -n flux-system delete --ignore-not-found \
  deployment helm-controller notification-controller
kubectl --kubeconfig ~/.kube/homelab.yaml -n flux-system delete --ignore-not-found \
  serviceaccount helm-controller notification-controller
kubectl --kubeconfig ~/.kube/homelab.yaml -n flux-system delete --ignore-not-found \
  service notification-controller webhook-receiver
kubectl --kubeconfig ~/.kube/homelab.yaml delete --ignore-not-found \
  crd helmreleases.helm.toolkit.fluxcd.io \
  alerts.notification.toolkit.fluxcd.io \
  providers.notification.toolkit.fluxcd.io \
  receivers.notification.toolkit.fluxcd.io
```

The generated file still contains stale RBAC binding subjects and the `allow-webhooks` NetworkPolicy for controllers that are not installed: `cluster-reconciler-flux-system` (cluster-admin) lists `helm-controller`, and `crd-controller-flux-system` lists other non-installed controller ServiceAccounts. They are harmless when those ServiceAccounts do not exist but remain until upstream `flux install --export` output changes or the generated file is post-processed; we leave the generated file as produced to avoid hand-maintaining it.

Node definitions, k3s configuration, and VM infrastructure live in [`oojhome/gitops`](https://github.com/oojhome/gitops).

## Image updates

Deploy images as `ghcr.io/oojhome/<app>-public:latest@sha256:...`. Each build publishes both `:latest` and `:sha-<short>` tags.

Renovate is already active on this repository. It updates GitHub Actions and digest-pinned image references under `clusters/`; CI validates every PR.

## Secrets

`.sops.yaml` targets the cluster age recipient and sets `encrypted_regex: ^(data|stringData)$`, so `apiVersion`, `kind`, and `metadata` stay plaintext while Secret data is encrypted. Its creation rule matches `clusters/.*secret\.yaml$`, so name secrets `secret.yaml` for automatic SOPS selection; `.yml` secrets are not selected by that rule, and validation requires a valid `sops` block on every `Secret` regardless of filename.

Create secrets as plain YAML files ending in `secret.yaml` and encrypt them in place:

```sh
nix develop --command sops --encrypt --in-place clusters/homelab/apps/<app>/secret.yaml
```

To edit or update an existing encrypted secret, extract the cluster age key `flux_sops_age_key` from `gitops`'s `secrets/homelab.yaml` into a private temporary file, use it via `SOPS_AGE_KEY_FILE`, and remove it when done. Never print the key. This requires the admin SSH key that can decrypt `gitops/secrets/homelab.yaml` and assumes the `gitops` repository is a sibling directory:

```sh
(
  set -euo pipefail
  key_file=$(mktemp)
  trap 'rm -f "$key_file"' EXIT
  chmod 600 "$key_file"
  (cd ../gitops && nix develop . --command sops --decrypt --extract '["flux_sops_age_key"]' secrets/homelab.yaml) > "$key_file"
  SOPS_AGE_KEY_FILE="$key_file" nix develop --command sops clusters/homelab/apps/<app>/secret.yaml
)
```

Commit and merge the updated secret, then wait for Flux to reconcile before restarting the Deployment because changes to `envFrom` Secret references do not roll pods automatically:

```sh
nix develop --command flux --kubeconfig ~/.kube/homelab.yaml reconcile kustomization flux-system --with-source
nix develop --command kubectl --kubeconfig ~/.kube/homelab.yaml -n <app> rollout restart deployment/<app>
```

The matching private key lives in `gitops`'s `secrets/homelab.yaml` (`flux_sops_age_key`) and is rendered by `gitops`'s sops template into `flux-system/sops-age` via the symlinked `01-sops-age.yaml` k3s manifest.
