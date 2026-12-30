# k8s

Kubernetes desired-state manifests for the `oojhome` homelab k3s cluster, reconciled by Flux CD.

- `clusters/homelab/` — Flux entrypoint for the homelab cluster (no workloads yet).
- Kubernetes secrets will be SOPS/age encrypted and consumed by Flux; plaintext secrets never belong here.

Node definitions, k3s configuration, and microVM infrastructure live in [`oojhome/gitops`](https://github.com/oojhome/gitops).
