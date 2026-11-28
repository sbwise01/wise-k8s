# Cluster GitHub Actions runners (workflow migration)

Move `sbwise01` CI/CD off GitHub-hosted `ubuntu-latest` onto the wise-k8s Actions Runner Controller scale sets (README To Do **#2**). Controller, `wise-k8s-homelab-arc` secret, and smoke set `arc-tf-wise-k8s` are already live ([To Do #1](ARC_SCALE_SET_CONTROLLER_ROLLOUT.md), smoke run [46182570887](https://github.com/sbwise01/wise-k8s/actions/runs/46182570887)).

**Status:** In progress. Plan merged; implementation PRs follow.

**README:** [To Do #1](../README.md)

---

## Architecture target

```text
GitHub Actions (sbwise01 CI/CD repos)
        │
        │  runs-on: arc-tf-<repo>     or     runs-on: arc-dind-<repo>
        ▼
AutoscalingListener   (pod in arc-systems)
        │
        ▼
EphemeralRunner       (pod in arc-runners, min 0)
        ├── arc-tf     sbwise/github-runners-aws-terraform, no Docker
        └── arc-dind   same image + privileged DinD sidecar
```

One `AutoscalingRunnerSet` per GitHub repository (personal-account limit). Shared SOPS secret `arc-github-app`, shared controller. Helm **install name** = workflow `runs-on`.

---

## Locked decisions

| # | Decision | Choice |
|---|----------|--------|
| 1 | Shapes (from To Do #1) | **`arc-tf`:** no DinD. **`arc-dind`:** `containerMode.type: dind`. Same runner image: `sbwise/github-runners-aws-terraform` (AWS CLI + Terraform; digest-pinned in scale-set values). DinD sidecar stays stock `docker:dind`. |
| 2 | Scale-set names | `arc-tf-<repo>` or `arc-dind-<repo>` (repo name as on GitHub, hyphens kept). Examples: `arc-tf-wise-k8s` (exists), `arc-dind-pms-docker`, `arc-tf-wise-aws-terraform-bootstrap`. |
| 3 | Expand / contract | **wise-k8s first:** vendor the scale set, wait for the listener Running. **Then** switch `runs-on` in that app repo. Never cut a workflow over to a label that is not registered yet. GitHub-hosted stays until the cluster job is green; then hosted is gone (no dual `runs-on` matrix). |
| 4 | First DinD proof | **`pms-docker`**, not a-cruet. Lighter Docker build than Maven-in-Docker; a real upgrade is waiting (`plexinc/pms-docker:1.43.5.11079-b3b13e506`). |
| 5 | pms-docker proving PR | After the `arc-dind-pms-docker` set is live: one `pms-docker` PR that (a) sets `runs-on: arc-dind-pms-docker` on `pr.yml` / `release.yml` and (b) bumps `Dockerfile` `FROM` to `index.docker.io/plexinc/pms-docker:1.43.5.11079-b3b13e506`. Title `feat: …` so wrapper `VERSION` goes **2.2.0 → 2.3.0**. That PR’s Verify & bump job **is** the DinD smoke. |
| 6 | Smoke workflow | Keep `.github/workflows/arc-smoke.yml` until `wise-k8s` terraform jobs run on `arc-tf-wise-k8s`. **Delete it** in the wise-k8s contract PR that switches `terraform-plan.yml` / `terraform-apply.yml`. |
| 7 | Helper jobs | Switch **every** `runs-on` in the in-scope workflows, including `escape-bot-trigger`. Do not leave a hosted job in the same workflow. |
| 8 | Limits | Each new set: `minRunners: 0`, `maxRunners: 1` until node headroom is observed. DinD is privileged. Avoid overlapping a-cruet Maven builds with other DinD jobs until measured. |
| 9 | Auth / OIDC | Same `arc-github-app` secret. AWS OIDC (`dockerhub-role`, `terraform-role`) stays Actions-issued. `cache-from: type=gha` stays (GitHub cache API, not runner-local). |
| 10 | Out of scope | Org-wide runners; `public_github/` clones; changing Flux image-automation (CD still follows `sbwise/pms-docker:<VERSION>`). Custom runner images are in `sbwise01/github-runners`. |

---

## Repos

| Repo | Shape | `runs-on` | Workflows |
|------|-------|-----------|-----------|
| `wise-k8s` | arc-tf (exists) | `arc-tf-wise-k8s` | `terraform-plan.yml`, `terraform-apply.yml`; then delete `arc-smoke.yml` |
| `wise-aws-terraform-bootstrap` | arc-tf | `arc-tf-wise-aws-terraform-bootstrap` | `terraform-plan.yml`, `terraform-apply.yml` |
| `pms-docker` | arc-dind | `arc-dind-pms-docker` | `pr.yml`, `release.yml` **(first DinD)** |
| `dockerhub-image-retention` | arc-dind | `arc-dind-dockerhub-image-retention` | `pr.yml`, `release.yml` |
| `route53-ddns` | arc-dind | `arc-dind-route53-ddns` | `pr.yml`, `release.yml` |
| `wise-home-index` | arc-dind | `arc-dind-wise-home-index` | `pr.yml`, `release.yml` |
| `a-cruet` | arc-dind | `arc-dind-a-cruet` | `pr.yml`, `release.yml` (heaviest; last among image repos) |
| `github-runners` | arc-dind | `arc-dind-github-runners` | `pr.yml`, `release.yml` (builds the custom runner image; first release stayed on `ubuntu-latest`) |

All new sets: `githubConfigUrl: https://github.com/sbwise01/<repo>`, `githubConfigSecret: arc-github-app`, namespace `arc-runners`, `controllerServiceAccount` `arc-systems` / `arc-gha-rs-controller`.

**Listeners** for 0.15.1 land in **`arc-systems`**, not `arc-runners`. Runner pods appear in `arc-runners` only while a job runs.

---

## PR series (after this plan merges)

Each row is merge → Flux reconcile (when wise-k8s) → cluster/CI check before the next, per `ENGINEERING.md`. Cross-repo: kustomize expand, then app `runs-on`.

| PR | Repo | What | Verify |
|----|------|------|--------|
| **1 (this)** | `wise-k8s` | This plan; README drops completed To Do #1 | Docs only |
| **2** | `wise-k8s` | Vendor `arc-dind-pms-docker` (chart 0.15.1, DinD, min 0 / max 1) | Done — listener Running |
| **3** | `pms-docker` | `runs-on: arc-dind-pms-docker`; Plex `FROM` bump | Done — `2.3.1` on Hub; Flux rolled Plex |
| **4 (this)** | `wise-k8s` | Vendor remaining DinD image-builder sets: `arc-dind-dockerhub-image-retention`, `arc-dind-route53-ddns`, `arc-dind-wise-home-index`, `arc-dind-a-cruet` (same chart/image/DinD, min 0 / max 1) | All four listeners Running in `arc-systems` |
| **5–8** | app repos | Switch `pr.yml` / `release.yml` `runs-on` (dockerhub-image-retention, route53-ddns, wise-home-index in parallel; **a-cruet last**) | Next CI job uses that cluster set; do not overlap a-cruet Maven-in-DinD with other DinD jobs |
| **9** | `wise-k8s` | Vendor `arc-dind-github-runners` | Listener Running |
| **10** | `github-runners` | Switch `pr.yml` / `release.yml` to `arc-dind-github-runners` | Verify & bump builds the runner image on that set |
| **12** | `wise-k8s` | Vendor `arc-tf-wise-aws-terraform-bootstrap` | Listener Running |
| **13** | `wise-aws-terraform-bootstrap` | Switch both terraform workflows to `arc-tf-wise-aws-terraform-bootstrap` | Next plan/apply job uses the cluster set |
| **14** | `wise-k8s` | Switch terraform workflows to `arc-tf-wise-k8s`; **delete** `.github/workflows/arc-smoke.yml` | Next terraform PR uses cluster runners; smoke workflow gone |

Do not start PRs 2+ until this plan merges.

---

## pms-docker proving PR (detail)

Today: `FROM … plexinc/pms-docker:1.43.3.10896-cb3ebc72d`, wrapper `VERSION` `2.2.0`, overlay pin `sbwise/pms-docker:2.2.0`.

1. Scale set `arc-dind-pms-docker` applied (PR 2).
2. `pms-docker` PR (PR 3):
   - Conventional Commit **`feat:`** (upstream Plex bump → minor wrapper).
   - `runs-on` on both jobs in `pr.yml` and the release job.
   - `Dockerfile` `FROM` pin `1.43.5.11079-b3b13e506`.
3. Cluster runner must successfully `docker/setup-buildx-action` + `docker/build-push-action` (test build, `push: false`).
4. Merge; `release.yml` builds/pushes `sbwise/pms-docker:2.3.0`; Flux `ImageUpdateAutomation` for plex.

If DinD or Buildx fails, fix the scale set / workflow **before** merging the Plex bump — do not fall back to `ubuntu-latest` on that PR.

---

## Vendor command (each new set)

Copy `iac/kustomize/gha-runner-scale-set/base/source/0.15.1/values.yaml`, set `githubConfigUrl`, `githubConfigSecret: arc-github-app`, min/max, `controllerServiceAccount`, and for DinD:

```yaml
containerMode:
  type: dind
```

```bash
helm template <runs-on-name> \
  oci://ghcr.io/actions/actions-runner-controller-charts/gha-runner-scale-set \
  --version 0.15.1 --namespace arc-runners \
  -f values-<repo>.yaml \
  > iac/kustomize/gha-runner-scale-set/base/source/0.15.1/<repo>.yaml
```

Add the rendered file to `base/kustomization.yaml` `resources`. Same Flux `Kustomization` `gha-runner-scale-set` (already SOPS, 1h).

---

## Verify (DinD / pms-docker)

```bash
kubectl -n arc-systems get pods | grep pms-docker   # listener
kubectl -n arc-runners get pods                     # empty unless a job is running
```

GitHub → `pms-docker` → the proving PR’s **Verify & bump** → green, runner name `arc-dind-pms-docker-runner-…`.
