# k8s

Kubernetes desired-state manifests for the `oojhome` homelab k3s cluster, reconciled by Flux CD.

- `clusters/homelab/flux-system/` — pinned Flux install (`gotk-components.yaml`, generated with `flux install --export --version=v2.10.2`) and sync objects. Applied by the `gitops` host bootstrap service from the flake-locked `k8s` input; Flux does not manage this directory.
- `clusters/homelab/apps/` — application manifests (currently `hello`), reconciled by Flux.
- Kubernetes secrets are SOPS/age encrypted and decrypted by Flux using the `flux-system/sops-age` Secret; plaintext secrets never belong here.

## Flux bootstrap and upgrades

`oojhome/gitops` pins this repository as a non-flake flake input. The `kube-1` guest waits for the local k3s API, applies `gotk-components.yaml` with server-side apply, waits for the Flux CRDs, then applies `gotk-sync.yaml`. Flux only reconciles `clusters/homelab/apps`; the host bootstrap owns `flux-system` and re-applies it on boot, so partial installs heal and there is only one owner.

To upgrade Flux, regenerate `gotk-components.yaml` in this repo, merge it, then bump the `k8s` input in `gitops` (`nix flake update k8s`) and switch the host. Editing app manifests only requires merging to `main`; Flux picks them up within a minute.

Node definitions, k3s configuration, and VM infrastructure live in [`oojhome/gitops`](https://github.com/oojhome/gitops).

## Image updates

`renovate.json` watches digest-pinned `ghcr.io/oojhome/*` images in `clusters/`. Install the Renovate GitHub App on this repository to enable automatic digest PRs; CI validates every PR.

## Secrets

Create secrets as plain YAML files ending in `secret.yaml` and encrypt them in place:

```sh
nix develop --command sops --encrypt --in-place clusters/homelab/apps/<app>/secret.yaml
```

`.sops.yaml` targets the cluster age recipient. The matching private key lives in `gitops`'s `secrets/homelab.yaml` (`flux_sops_age_key`) and is applied by `kube-1`'s bootstrap service as `flux-system/sops-age`.
