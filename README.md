# k8s

Kubernetes desired-state manifests for the `oojhome` homelab k3s cluster, reconciled by Flux CD.

- `clusters/homelab/flux-system/` — pinned Flux install (`gotk-components.yaml`, generated with `flux install --export --version=v2.10.2`) and sync objects.
- `clusters/homelab/apps/` — application manifests (currently `hello`).
- Kubernetes secrets will be SOPS/age encrypted and consumed by Flux; plaintext secrets never belong here.

## Bootstrap

Once the k3s cluster is running, apply the Flux components and sync once from a machine with kubeconfig:

```sh
kubectl apply --server-side -f clusters/homelab/flux-system/gotk-components.yaml
kubectl apply -f clusters/homelab/flux-system/gotk-sync.yaml
```

Flux then watches this public repo over HTTPS and reconciles `clusters/homelab` on `main`.

Node definitions, k3s configuration, and microVM infrastructure live in [`oojhome/gitops`](https://github.com/oojhome/gitops).
