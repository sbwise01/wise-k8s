# Actions Runner Controller (scale set) rollout

Install GitHub’s **[Actions Runner Controller](https://docs.github.com/en/actions/how-tos/manage-runners/use-actions-runner-controller/quickstart)** **scale-set controller** on wise-k8s so later work can move CI/CD off GitHub-hosted runners (README To Do **#2**).

**Status:** Complete. Smoke workflow [46182570887](https://github.com/sbwise01/wise-k8s/actions/runs/46182570887) ran on `arc-tf-wise-k8s`. Workflow migration is To Do **#2**: [`ARC_CLUSTER_RUNNERS_ROLLOUT.md`](ARC_CLUSTER_RUNNERS_ROLLOUT.md).

**README:** [To Do list](../README.md)

---

## Architecture target

```text
GitHub Actions (sbwise01 repos)
        │
        │  workflow job queued, runs-on: <scale-set name>
        ▼
AutoscalingListener  (arc-runners)
        │
        ▼
gha-runner-scale-set-controller  (arc-systems)
        │
        ▼
EphemeralRunner  (arc-runners, min 0)
        ├── terraform / OIDC jobs     — stock runner image, no Docker
        └── image-build jobs          — same image + DinD sidecar
```

Two Helm charts, two namespaces (GitHub’s split):

| Chart | Namespace | Role |
|-------|-----------|------|
| `gha-runner-scale-set-controller` | `arc-systems` | Operator + CRDs (`AutoscalingRunnerSet`, listener, ephemeral runner) |
| `gha-runner-scale-set` | `arc-runners` | One install per GitHub repo URL (personal account cannot register account-wide runners) |

**This To Do (#1)** shipped the **controller** and a **single smoke-test scale set**. Migrating `pr.yml` / `release.yml` / terraform workflows is To Do **#2**.

---

## Locked decisions

| # | Decision | Choice |
|---|----------|--------|
| 1 | Install model | GitOps in `wise-k8s` — **vendored YAML only** (`helm template` of the official OCI charts). Flux `Kustomization`. **No** live `HelmRelease`. Same pattern as kgateway / cert-manager. |
| 2 | Chart pin | `gha-runner-scale-set-controller` and `gha-runner-scale-set` **0.15.1** (`oci://ghcr.io/actions/actions-runner-controller-charts/…`). Record chart digest in the versioned `kustomization.yaml` comment. |
| 3 | Namespaces | Controller: **`arc-systems`**. Runners / listeners: **`arc-runners`**. Do not colocate. |
| 4 | GitHub scope | Personal account `sbwise01`. `githubConfigUrl` is **per repository** (`https://github.com/sbwise01/<repo>`). There is no user-level runner URL. |
| 5 | Auth for scale sets | Dedicated GitHub App **`wise-k8s-homelab-arc`**, **not** `wise-k8s-homelab-cursor`. Repo permissions: **Administration** read/write (required at repository scope), **Metadata** read. Install on **All repositories**. No org “Self-hosted runners” permission (user account). Secret via **SOPS** + Flux `decryption.provider: sops` (`alias/sops`). |
| 6 | Do not reuse `wise-k8s-homelab-cursor` | That app is the coding-agent identity (contents / PRs). ARC needs Administration to register runners. Keep the two apps separate. |
| 7 | Controller vs scale set | Controller needs **no** GitHub credential. The listener in each scale set does. |
| 8 | Runner image | Stock **`ghcr.io/actions/actions-runner`**, whatever tag the **0.15.1** chart ships (pin it in vendor comments). No custom image with Maven/Go/Terraform baked in. Jobs keep using `docker build`, `hashicorp/setup-terraform`, and AWS OIDC the same as on `ubuntu-latest`. |
| 9 | Two scale-set shapes | Same image, different `containerMode`. **`arc-tf`:** no DinD — terraform plan/apply (`wise-k8s`, `wise-aws-terraform-bootstrap`). **`arc-dind`:** `containerMode.type: dind` — image CI/CD (`a-cruet`, `wise-home-index`, `route53-ddns`, `pms-docker`, `dockerhub-image-retention`). Do not put terraform jobs on DinD (privileged RAM for no gain). |
| 10 | First scale set (this To Do) | Smoke set registered to **`sbwise01/wise-k8s`** using the **`arc-tf`** shape (no DinD). Helm release / `runs-on` name **`arc-tf-wise-k8s`**. `minRunners: 0`, `maxRunners: 1`. Proves controller + listener + OIDC-capable runner. DinD is **not** smoked here; first `arc-dind` set is To Do #2 on an image-build repo. |
| 11 | Out of scope (this To Do) | Switching existing workflows’ `runs-on` (To Do #2); org-wide runners; enterprise runners; Vault-backed ARC secrets; IRSA on runner pods (Actions OIDC to AWS stays the GitHub token issuer); custom runner images. |
| 12 | Dual-run | GitHub-hosted runners keep serving CI until To Do #2. Smoke workflow is **dispatch-only** so it cannot block merge. |

---

## Constraints (homelab)

- **Personal account** — one `AutoscalingRunnerSet` per repo that should have cluster runners. To Do #2 adds **`arc-tf`** for `wise-aws-terraform-bootstrap` and **`arc-dind`** for `a-cruet`, `wise-home-index`, `route53-ddns`, `pms-docker`, `dockerhub-image-retention`.
- **DinD** is privileged and RAM-heavy (a-cruet Maven-in-Docker is the worst case). Use it only on image-build scale sets. `maxRunners: 1` until node headroom is observed. Terraform sets stay unprivileged.
- **Egress** — runner pods must reach `github.com`, `ghcr.io`, Docker Hub, and AWS STS (existing cluster egress is assumed sufficient).
- **Flux SOPS interval** — any Kustomization that decrypts the ARC GitHub App secret should use a **1h** idle interval (same KMS budget note as `acruet` / `keycloak`), not 10m.

---

## PR series (after this plan merges)

| PR | Repo | What | Verify on cluster |
|----|------|------|-------------------|
| **1 (this)** | `wise-k8s` | This plan + README pointer | Docs only |
| **2** | `wise-k8s` | Vendor controller **0.15.1** into `iac/kustomize/gha-runner-scale-set-controller/base/0.15.1/`, overlay, Flux `Kustomization` `gha-runner-scale-set-controller` | `kubectl -n arc-systems get deploy,crd` — controller Running; CRDs `autoscalingrunnersets.actions.github.com` (and siblings) Established |
| **3** | *(Brad, not git)* | Create GitHub App `wise-k8s-homelab-arc`, generate PEM, install All repositories | App id + installation id noted |
| **4** | `wise-k8s` | SOPS secret `arc-github-app` in `arc-runners` (`github_app_id`, `github_app_installation_id`, `github_app_private_key`); Flux decryption on the scale-set Kustomization | Secret exists in-cluster after reconcile (data keys present, not empty) |
| **5** | `wise-k8s` | Vendor `gha-runner-scale-set` smoke install for `https://github.com/sbwise01/wise-k8s`, **`arc-tf` shape (no DinD)**, name `arc-tf-wise-k8s`, min 0 / max 1; dispatch-only workflow `.github/workflows/arc-smoke.yml` with `runs-on: arc-tf-wise-k8s` | Listener pod in `arc-runners`; dispatch smoke workflow; ephemeral runner pod appears then goes away; workflow green |

Each PR is one merge → Flux reconcile → cluster check before the next, per `ENGINEERING.md`.

---

## Phase details

### Phase 2 — controller only

Vendor command (record digest in comments):

```bash
mkdir -p iac/kustomize/gha-runner-scale-set-controller/base/0.15.1/source
helm template arc \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set-controller \
  --version 0.15.1 \
  --namespace arc-systems \
  > iac/kustomize/gha-runner-scale-set-controller/base/0.15.1/source/controller.yaml
```

Overlay points at `base/0.15.1`. Flux path `./iac/kustomize/gha-runner-scale-set-controller/overlays`. No `dependsOn` (no GitHub secret yet). `prune: true`.

### Phase 3 — GitHub App (Brad)

Settings → Developer settings → GitHub Apps → New:

- Name: `wise-k8s-homelab-arc`
- Homepage: `https://github.com/actions/actions-runner-controller` (upstream docs) or `https://home.bradandmarsha.com/`
- Webhook: inactive
- Repository permissions: Administration **Read and write**, Metadata **Read**
- Organization / Account permissions: none
- Only on this account → Install → **All repositories**

Do **not** grant this app to the coding agent.

### Phase 4 — SOPS secret

Shape (unencrypted illustration):

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: arc-github-app
  namespace: arc-runners
type: Opaque
stringData:
  github_app_id: "…"
  github_app_installation_id: "…"
  github_app_private_key: |
    -----BEGIN RSA PRIVATE KEY-----
    …
```

Encrypt with existing `alias/sops` (`encrypted_regex: ^(data|stringData)$`). Namespace `arc-runners` can be created here (or in phase 5) so the secret is valid.

### Phase 5 — smoke scale set

Vendor `gha-runner-scale-set` with values equivalent to:

- `githubConfigUrl: https://github.com/sbwise01/wise-k8s`
- `githubConfigSecret: arc-github-app` (secret **name**, not inline PEM)
- `minRunners: 0` / `maxRunners: 1`
- **no** `containerMode` / no DinD (`arc-tf` shape)

Helm **install name** must equal workflow `runs-on`: `arc-tf-wise-k8s`.

Smoke workflow: `workflow_dispatch` only, one job `runs-on: arc-tf-wise-k8s`, `echo` step. Does not replace `terraform-plan.yml`. Does not exercise Docker; that waits for an `arc-dind` set in To Do #2.

---

## Verify (controller PR)

```bash
kubectl -n arc-systems get pods
kubectl get crd | grep actions.github.com
```

Controller Ready. No runner pods yet.

## Verify (smoke PR)

```bash
kubectl -n arc-runners get pods
# listener Running; runner pod only while the dispatched workflow is in progress
```

GitHub → `wise-k8s` → Actions → **ARC smoke** → Run workflow → green. Settings → Actions → Runners shows the scale set while the job runs (ephemeral).

---

## Follow-on (not this To Do)

To Do **#2**: one scale set per CI/CD repo, then switch `runs-on` from `ubuntu-latest` **per workflow** (expand: keep hosted until the cluster set is green; contract: drop hosted).

- Terraform repos (`wise-k8s`, `wise-aws-terraform-bootstrap`) → **`arc-tf`** (this To Do’s smoke set is the first of these).
- Image-build repos → **`arc-dind`** (first DinD proof is `a-cruet` or another Docker workflow repo, not `wise-k8s`).
- Both shapes use `ghcr.io/actions/actions-runner`. AWS OIDC (`dockerhub-role`, `terraform-role`) stays Actions-issued; no runner-pod IRSA.
