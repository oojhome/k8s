# k8s

Kubernetes desired-state manifests for the `oojhome` homelab k3s cluster, reconciled by Flux CD.

- `clusters/homelab/flux-system/`: pinned Flux install (`gotk-components.yaml`, generated with `flux install --export --version=v2.10.2 --components=source-controller,kustomize-controller`) and sync objects. Applied by the `gitops` host bootstrap service from the flake-locked `k8s` input; Flux does not manage this directory. Only the source and kustomize controllers are installed; Helm and notification controllers are unused and intentionally omitted.
- `clusters/homelab/apps/`: plain Kubernetes manifests (currently `hello`), reconciled by Flux. The Flux Kustomization reconciles `./clusters/homelab/apps` recursively, so Flux never touches `flux-system/`.
- Kubernetes secrets are SOPS/age encrypted and decrypted by Flux using the `flux-system/sops-age` Secret; plaintext secrets never belong here.

## Manifest conventions

This repository uses raw Kubernetes manifests, not Kustomize. There are no `kustomization.yaml` files and no registration step: Flux automatically discovers all YAML files under `clusters/homelab/apps`.

To add an application, create a directory under `clusters/homelab/apps/<app>/` following the `hello` layout (`namespace.yaml`, `deployment.yaml`, `service.yaml`, and so on) and set explicit `metadata.namespace: <app>` on every namespaced resource.

Run `nix run .#validate` (or `nix flake check`) before opening a PR. Validation checks plain manifests against Kubernetes schemas, requires every `Secret` to have a top-level SOPS block, checks Flux bootstrap YAML syntax, and validates `renovate.json`.

## Flux bootstrap and upgrades

`oojhome/gitops` pins this repository as a non-flake flake input. The `kube-1` guest waits for the local k3s API, applies `gotk-components.yaml` with server-side apply, waits for the Flux CRDs, then applies `gotk-sync.yaml`. Flux only reconciles `clusters/homelab/apps`; the host bootstrap owns `flux-system` and re-applies it on boot, so partial installs heal and there is only one owner.

To upgrade Flux, regenerate `gotk-components.yaml` in this repo, merge it, then bump the `k8s` input in `gitops` (`nix flake update k8s`). `comin` on `kube-1` applies the updated bootstrap service automatically; no manual host switch is needed. Editing app manifests only requires merging to `main`; Flux picks them up within a minute.

```sh
nix develop --command flux install --export --version=v2.10.2 --components=source-controller,kustomize-controller > clusters/homelab/flux-system/gotk-components.yaml
```

Node definitions, k3s configuration, and VM infrastructure live in [`oojhome/gitops`](https://github.com/oojhome/gitops).

## Image updates

Deploy images as `ghcr.io/oojhome/<app>-public:latest@sha256:...`. Each build publishes both `:latest` and `:sha-<short>` tags.

Renovate is already active on this repository. It updates GitHub Actions and digest-pinned image references under `clusters/`; CI validates every PR.

## Secrets

Create secrets as plain YAML files ending in `secret.yaml` and encrypt them in place:

```sh
nix develop --command sops --encrypt --in-place clusters/homelab/apps/<app>/secret.yaml
```

Edit or update an existing encrypted secret in place (with the cluster age key available to `sops`, see below):

```sh
nix develop --command sops clusters/homelab/apps/<app>/secret.yaml
```

Commit and merge the updated secret, then restart the Deployment because changes to `envFrom` Secret references do not roll pods automatically:

```sh
nix develop --command kubectl --kubeconfig ~/.kube/homelab.yaml -n <app> rollout restart deployment/<app>
```

`.sops.yaml` targets the cluster age recipient. The matching private key lives in `gitops`'s `secrets/homelab.yaml` (`flux_sops_age_key`) and is applied by `kube-1`'s bootstrap service as `flux-system/sops-age`.
