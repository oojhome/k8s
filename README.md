# k8s

Kubernetes desired-state manifests for the `oojhome` homelab k3s cluster, reconciled by Flux CD.

- `clusters/homelab/flux-system/`: pinned Flux install (`gotk-components.yaml`, generated with `flux install --export --version=v2.10.2 --components=source-controller,kustomize-controller`) and sync objects. Applied by the `gitops` host bootstrap service from the flake-locked `k8s` input; Flux does not manage this directory. Only the source and kustomize controllers are installed; Helm and notification controllers are unused and intentionally omitted.
- `clusters/homelab/apps/`: plain Kubernetes manifests (currently `hello`), reconciled by Flux. The Flux Kustomization reconciles `./clusters/homelab/apps` recursively, so Flux never touches `flux-system/`.
- Kubernetes secrets are SOPS/age encrypted and decrypted by Flux using the `flux-system/sops-age` Secret; plaintext secrets never belong here.

## Manifest conventions

This repository uses raw Kubernetes manifests, not Kustomize. There are no `kustomization.yaml` files; validation fails if any are added under `clusters/homelab/apps`.

Every YAML file under `clusters/homelab/apps` is automatically applied by Flux. There is no file list and no registration step, so do not put scratch or backup manifests there. The Flux Kustomization uses `prune: true`, so deleting a manifest from Git deletes the corresponding live object. It has no `wait` or `healthChecks`, so a `Ready` Flux Kustomization means the desired objects were applied, not that workloads are healthy or rolled out; use `kubectl rollout status` to check workload health.

To add an application, create a directory under `clusters/homelab/apps/<app>/` following the `hello` layout (`namespace.yaml`, `deployment.yaml`, `service.yaml`, and so on). Every namespaced resource must set explicit `metadata.namespace: <app>`. Cluster-scoped resources may omit `metadata.namespace`; the allowed kinds are `Namespace`, `CustomResourceDefinition`, `ClusterRole`, `ClusterRoleBinding`, `StorageClass`, `PersistentVolume`, `IngressClass`, and `PriorityClass`.

## Validation

Run `nix run .#validate` before opening a PR. It works from any directory; pass a repository path as an argument to validate another checkout. `nix flake check` builds and runs the same validator against a copy of the flake source using pinned offline Kubernetes schemas.

Validation checks every YAML file under `clusters/`, including `flux-system`:

- YAML syntax is parsed for all documents.
- `Secret` documents in any cluster path must have a valid top-level `sops` block. Validation checks non-empty encrypted age recipients, `mac`, `version`, `lastmodified`, and encrypted `data`/`stringData` envelopes; plaintext values and empty or malformed `sops` metadata fail.
- Documents are schema-validated with kubeconform (`-strict -summary -ignore-missing-schemas`) after stripping only the top-level `sops` block, so encrypted string values remain strings and are still schema-checked. `-ignore-missing-schemas` is intentional and skips only kinds absent from the upstream schema store (Flux CRs and CRD definitions); built-in Kubernetes resources, including Flux controller manifests, are strictly validated.
- `renovate.json` is validated with jq.

## Flux bootstrap and upgrades

`oojhome/gitops` pins this repository as a non-flake flake input. The `kube-1` guest waits for the local k3s API, applies `gotk-components.yaml` with server-side apply, waits for the Flux CRDs, then applies `gotk-sync.yaml`. Flux only reconciles `clusters/homelab/apps`; the host bootstrap owns `flux-system` and re-applies it on boot, so partial installs heal and there is only one owner.

To upgrade Flux, regenerate `gotk-components.yaml` in this repo, merge it, then bump the `k8s` input in `gitops` (`nix flake update k8s`). `comin` on `kube-1` applies the updated bootstrap service automatically; no manual host switch is needed. Editing app manifests only requires merging to `main`; Flux picks them up within a minute.

```sh
nix develop --command flux install --export --version=v2.10.2 --components=source-controller,kustomize-controller > clusters/homelab/flux-system/gotk-components.yaml
```

### Trimming Flux controllers

Applying a smaller `gotk-components.yaml` does not delete resources that are no longer present. If you trim or remove controllers, delete the old resources manually or ensure the bootstrap prunes them. For the current trim from the full install to source and kustomize controllers, the old Helm and notification controller resources are:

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

The generated file still contains stale RBAC binding subjects for controllers that are not installed: `cluster-reconciler-flux-system` (cluster-admin) lists `helm-controller`, and `crd-controller-flux-system` lists other non-installed controller ServiceAccounts. They are harmless when those ServiceAccounts do not exist, but should be cleaned if you want the bindings trimmed. The `gitops` recovery is cleaning up the live old controllers in the cluster.

Node definitions, k3s configuration, and VM infrastructure live in [`oojhome/gitops`](https://github.com/oojhome/gitops).

## Image updates

Deploy images as `ghcr.io/oojhome/<app>-public:latest@sha256:...`. Each build publishes both `:latest` and `:sha-<short>` tags.

Renovate is already active on this repository. It updates GitHub Actions and digest-pinned image references under `clusters/`; CI validates every PR.

## Secrets

`.sops.yaml` targets the cluster age recipient and sets `encrypted_regex: ^(data|stringData)$`, so `apiVersion`, `kind`, and `metadata` stay plaintext while Secret data is encrypted.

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

The matching private key lives in `gitops`'s `secrets/homelab.yaml` (`flux_sops_age_key`) and is applied by `kube-1`'s bootstrap service as `flux-system/sops-age`.
