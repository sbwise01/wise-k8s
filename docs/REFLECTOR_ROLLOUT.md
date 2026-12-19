# Reflector (replace secret-copy CronJobs)

Cross-namespace Secret copies today are hand-rolled Jobs + CronJobs. Replace them with **[emberstack Reflector](https://github.com/emberstack/kubernetes-reflector)** so a source Secret update is mirrored immediately, without per-app RBAC and `alpine/k8s` kubectl loops. Former README To Do **#1**.

**Status:** Complete (2026-12-19). PR 1–5 merged. All three secret copies use Reflector dest `reflects`. OpenVPN tls-crypt / oauth2 cookie Job remains (not a copy).

**README:** [To Do #1](../README.md) complete 2026-12-19.

---

## Why this shape

Three copies exist, all the same idea (read Secret in namespace A, `kubectl apply` in namespace B):

| Source | Destination | Today |
|--------|-------------|--------|
| `keycloak-db-app` (`keycloak-cnpg`) | `keycloak` | Reflector dest `reflects` ([`KEYCLOAK.md`](KEYCLOAK.md)) |
| `acruet-db-app` (`acruet-cnpg`) | `acruet` | Reflector dest `reflects` |
| `openvpn-oidc-client` (`keycloak`) | `openvpn` | Reflector dest `reflects` |

Reflector watches annotated Secrets/ConfigMaps and copies `data` into mirrors. That matches the To Do. **ExternalSecrets / ESO** is a different product (external APIs, ClusterSecretStore). Out of scope.

**Not this To Do** (not secret mirrors): Rook dashboard Alertmanager CronJob, a-cruet admin-ops CronJobs, `dockerhub-image-retention`, OpenVPN **tls-crypt** / oauth2 cookie generation (those are created in-cluster, not copied). plex-cnpg has no cross-namespace copy today.

---

## Architecture target

```text
keycloak-cnpg / acruet-cnpg / keycloak
        │  source Secret
        │  reflection-allowed + allowed-namespaces
        ▼
   Reflector (ns reflector)
        │  copies .data
        ▼
keycloak / acruet / openvpn
        │  dest Secret
        │  reflects: "<src-ns>/<src-name>"
        ▼
   Keycloak CR / a-cruet Deployments / openvpn-auth-oauth2
```

Mirrors keep the **same name** as the source (already true for every CronJob above).

---

## Locked decisions

| # | Decision | Choice |
|---|----------|--------|
| 1 | Controller | **emberstack kubernetes-reflector** **10.0.81**. Not ESO, not another CronJob generator. |
| 2 | Install model | GitOps in `wise-k8s` — **vendored YAML** (`helm template` of the OCI chart). Flux `Kustomization`. **No** live `HelmRelease`. Same pattern as kgateway / ARC. |
| 3 | Namespace | Dedicated **`reflector`**. Do not put it in `kube-system`. |
| 4 | Image | Chart default `docker.io/emberstack/kubernetes-reflector:10.0.81`. Record the **linux/amd64** digest in the versioned `kustomization.yaml` comment at vendor time. |
| 5 | Mirror style | **Destination `reflects`**, not source `reflection-auto-enabled`. Auto-mirrors **skip** a namespace if the name already exists (every dest here already exists). Auto-enabled on CNPG `inheritedMetadata` would also try to copy **superuser** / replication secrets into the app namespace. |
| 6 | CNPG source annotations | Add `reflection-allowed: "true"` and `reflection-allowed-namespaces: "<app-ns>"` on each Cluster **`spec.inheritedMetadata.annotations`** (CNPG owns `*-db-app`; kubectl-annotate would not stick). Prometheus scrape annotations stay. Do **not** set `reflection-auto-*` there. Pods inherit the allowed annotations; Reflector only watches Secrets/ConfigMaps. |
| 7 | Destination objects | Git-managed Secret **stubs** (same name, `type: Opaque`, **no `data`**) with `reflector.v1.k8s.emberstack.com/reflects: "<src-ns>/<src-name>"`. Flux owns metadata; Reflector owns `data`. |
| 8 | OpenVPN bootstrap | After the OIDC copy is reflected, the CronJob goes away. The bootstrap Job **keeps** tls-crypt + oauth2 cookie generation until README To Do **#2** (agent AWS / SOPS) can own those secrets. Drop only the OIDC `kubectl` copy from that Job. |
| 9 | Out of scope (v1) | Reflecting TLS/cert-manager secrets; cluster-wide pull secrets; plex-cnpg; VPA; ConfigMap mirrors; replacing non-mirror CronJobs. |

---

## Conventions

| Item | Value |
|------|--------|
| Git layout | `iac/kustomize/reflector/base/10.0.81/` + `overlays/` |
| Flux | `iac/kustomize/fluxcd/kustomizations/reflector.yaml` — `path: ./iac/kustomize/reflector/overlays`, `prune: true`, interval **10m** (no SOPS). App Kustomizations that consume a mirror add `dependsOn: reflector` when they migrate. |
| Resources | Modest requests (same order as ARC controller): cpu **25m**, memory **64Mi**, memory limit **128Mi**. |
| Annotation prefix | `reflector.v1.k8s.emberstack.com/` |

Destination stubs (shape, not live YAML in this PR):

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: keycloak-db-app   # or acruet-db-app / openvpn-oidc-client
  namespace: keycloak     # or acruet / openvpn
  annotations:
    reflector.v1.k8s.emberstack.com/reflects: "keycloak-cnpg/keycloak-db-app"
type: Opaque
```

CNPG source (add to existing `inheritedMetadata.annotations`):

```yaml
reflector.v1.k8s.emberstack.com/reflection-allowed: "true"
reflector.v1.k8s.emberstack.com/reflection-allowed-namespaces: "keycloak"  # acruet for acruet-db
```

`openvpn-oidc-client` is a Git/SOPS Secret in `keycloak`. Allowed annotations are a **kustomize patch** (`keycloak/base/patches/openvpn-oidc-reflect.yaml`) so the SOPS MAC is untouched. Do not edit the encrypted file’s metadata.

---

## Expand / contract

| Phase | What |
|-------|------|
| **Expand** | Install Reflector. CronJobs keep copying. |
| **Migrate** | Per app: source allowed annotations + dest `reflects` stub; delete that app’s sync CronJob (and bootstrap Job if it only existed to copy). |
| **Contract** | Delete leftover Roles / RoleBindings / ServiceAccounts for the sync SAs. |

Do not delete a CronJob until the dest Secret shows a Reflector `reflected-version` annotation and the consumer still works.

---

## PR series (after this plan merges)

Each row is merge → Flux reconcile → verify, one change at a time.

| PR | What | Verify |
|----|------|--------|
| **1** | This plan; README To Do **#1** points here | Docs only — merged |
| **2** | Vendor chart **10.0.81** into `iac/kustomize/reflector/`, overlay, Flux `Kustomization` `reflector` | Merged — 1/1 Running |
| **3** | Keycloak: CNPG `inheritedMetadata` + dest stub in `keycloak`; remove `db-credentials-sync.yaml`; `dependsOn: reflector`; update [`KEYCLOAK.md`](KEYCLOAK.md) | Merged — dest `reflected-version`; CronJob gone; Keycloak Ready |
| **4** | a-cruet: same for `acruet-db-app` | Merged — dest `reflected-version`; CronJob gone; user + admin Ready |
| **5 (this)** | OpenVPN: kustomize patch on SOPS `openvpn-oidc-client`; dest stub in `openvpn`; drop OIDC CronJob + OIDC copy from bootstrap; keep tls-crypt/cookie Job | Dest has `reflected-version`; no `openvpn-oidc-secret-sync`; oauth2 sidecar Ready |

Vendor command (record digest in comments):

```bash
mkdir -p iac/kustomize/reflector/base/10.0.81/source
helm template reflector \
  oci://ghcr.io/emberstack/helm-charts/reflector \
  --version 10.0.81 \
  --namespace reflector \
  --set resources.requests.cpu=25m \
  --set resources.requests.memory=64Mi \
  --set resources.limits.memory=128Mi \
  > iac/kustomize/reflector/base/10.0.81/source/reflector.yaml
```

---

## Risks

| Risk | Mitigation |
|------|------------|
| Auto-mirror skipped because dest already exists | Do not use `reflection-auto-enabled`; dest `reflects` on the existing name |
| CNPG `inheritedMetadata` would auto-copy superuser | Never set `reflection-auto-*` on the Cluster; allowed-namespaces is only the app ns |
| Flux stub Secret wipes `data` on apply | Stub has **no `data`/`stringData`**; Reflector writes `data`. Verify dest keys still present right after reconcile |
| Reflector down ⇒ stale dest | Same class of failure as a missed CronJob tick; `dependsOn: reflector` on consumers after migrate |
| OpenVPN bootstrap still copies OIDC | PR 5 dropped that copy and the keycloak read Role; Job only writes tls-crypt / cookie |

---

## Verify (after PR 2+)

```bash
kubectl -n reflector get deploy,pods
# PR 3:
kubectl -n keycloak get secret keycloak-db-app -o jsonpath='{.metadata.annotations}{"\n"}'
kubectl -n keycloak get cronjob
# PR 5:
kubectl -n openvpn get secret openvpn-oidc-client -o jsonpath='{.metadata.annotations}{"\n"}'
kubectl -n openvpn get cronjob
```
