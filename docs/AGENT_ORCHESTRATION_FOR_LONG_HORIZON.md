# Agent orchestation for long horizon project management

## Summary
My work with Cursor/Grok Build agent so far has yielded excellent feature delivery in my kubernetes homelab.  For this project, my intent is to supercharge that work product by having multiple independent agents perform work I normally do, more specifically the rollout testing, resource provisioning, and feature delivery coordination.  My vision is that I can describe a new long horizon product I want, hand that off to Grok Build via a prompt, then Grok Build launches a new team of agents to build what Grok normally does, and then Grok notifies me when the product is ready for verification and launch.

## Product requirements
1. Sandboxed agents running in kubernetes
2. Long term coordinated memory for agents
3. Project tracking memory
4. Agents with different agendas
   - Devops agent prioritizes Gitops, scalability, and reliability
   - Backend engineer agent prioritizes performance, source clarity, design patterns
   - Frontend engineer agent prioritizes human usability, separation of UI and Backend
   - Database engineer agent prioritizes data protection and access efficiency
   - Project manager agent coordinates agent assignments and task completion ordering to meet the requirements from the product manager agent
   - Product manager agent owns the vision of the long horizon project and feature definition
   - Compliance agent owns ensureing that the standards in ENGINEERING.md are followed
   - Quality assurance agent owns feature, stress, performance, and scalability testing of new features
5. Credentials injection so that no agent is given real credentials to external resources

## Technical requirements
1. Works mainly in the wise-k8s homelab cluster.
2. Grok Build agent prompts me if a need exists for external resources (i.e. router changes, cloud resources, external DNS resources, etc..)
3. Grok Build agent prompts me if new cluster resources (nodes, storage, network) need to be added to the cluster
4. Does not test on "launched" products, always creates new instances of pods, database, storage, credentials, etc..
5. Each long horizon project should go through a provisioning, development, qa, delivery, and de-provision cycle, with multiple inner cycles on development, qa, and delivery expected.

---

## Locked so far (grill)

- Inner cycles must not land on **launched** `sbwise01/wise-k8s` `main` / live Flux. You still merge (and verify) **launch**.
- Preview Git is **separate repositories**, not a branch on live `wise-k8s`.
- Router, AWS, public DNS, Docker Hub, and new cluster hardware stay **external resource requests** to you even if preview Git is self-serve.
- Preview Git identity must not be able to merge live `sbwise01/wise-k8s` (today’s Cursor App is installed on **all** `sbwise01` repos, so it cannot be the preview merger).
- Isolation goal is **usage stability** (don’t break launched apps), not a security boundary against hostile agents.
- Preview is a **second physical cluster**, not namespaces or vcluster on live.
- WAN: live stays **Socket Fiber + TP-Link AX3000**; preview uses **Starlink** plus a **second router** (need not be TP-Link).
- **Hard prerequisite:** upgrade live to **new 10/20 GbE nodes** (Rook), then **today’s three nodes become the preview cluster**. No agent team until that cutover is done. 10 vs 20 GbE is a live-upgrade decision, not this product.
- **Grok Build** is the front door only: take your prompt, **launch** the in-cluster team, **notify** you when the product is ready for verification/launch. It is **not** a primary builder. Construction, Git, QA, and inner cycles run as **worker agents on the preview cluster**.
- Org chart: **you = owner/CEO**; **Grok Build = CTO** (staffing, technical direction, escalation); in-cluster **product manager** owns the written spec/vision; other in-cluster agents are workers. Grok does not replace you as launch authority.
- **Page you** only when the team **cannot make progress**: (1) a **resource that does not exist** (cluster hardware, router, cloud, DNS, …), or (2) a **conflict from ambiguity in the long-horizon project** that neither the in-cluster team nor Grok can resolve. Grok may resolve technical/process disputes without you when the spec is clear enough. Launch is still you.
- **`ENGINEERING.md` is not optional.** If a worker (or PM schedule) wants a forbidden path (live `HelmRelease`, merge to launched `main`, skip expand/contract), **Grok + Compliance refuse** and continue on a compliant path. **No page.** A page happens only if a compliant path is impossible without a new resource or an unresolvable spec hole.
- **Credentials:** [Agent Substrate–style egress injection](https://ate.dev/docs/guides/egress-credential-injection/). Cluster agents **never hold** external secrets. They send a **placeholder** header; the sandbox/gateway **checks policy** and **replaces** it with the real credential on the way out. Limits (from that model): HTTP(S) the gateway can terminate; no placeholder header ⇒ no swap; a host that echoes request headers can leak the secret — so credentials attach only to **named** hosts, never `*`. Preview **in-cluster** kube can be the pod’s ServiceAccount (not an “external” secret). Live kube / `sbwise01` / AWS / TP-Link must not be injectable unless policy explicitly allows (they should not).
- **`EgressPolicy`:** **you own** it; **Grok (CTO) manages** it (draft, apply what you accepted). **Default deny** — no host, no swap, no connect unless listed. At **project launch**, Grok prompts with **required egress for this horizon**; you **accept**, **propose changes**, or **cancel the project**. Mid-horizon, a **new** host is the same prompt (it is a missing resource), not a silent policy edit by workers.

---

## Cluster — locked / rejected

| Option | Status |
|--------|--------|
| Namespaces + second Flux on live | **Rejected** — accidents (wrong context, prune, MetalLB) hit launched services |
| vcluster on live nodes | **Rejected** for this product — still shares live API/kubelet/Rook blast radius more than you want once old nodes are free |
| Second kubelet on the **same OS** as live | **Rejected** — two CNIs, VIP/ARP, Rook disks; uglier ops |
| VMs on live hosts | Not chosen; superseded by moving live off those boxes |
| Cloud kube | Not needed; you already have Starlink + a hardware reuse path |
| Second physical cluster | **Locked** — after live cutover, old nodes are preview on Starlink |

---

## Git — options (not locked)

Need: a place agents can merge without you; live GitHub stays Brad-only. Creating a **new** preview app repo (e.g. a preview `route53-ddns`) is either an external request or an agent job, depending on the option.

### Rejected

| Option | Why not |
|--------|---------|
| `preview` branch on live `sbwise01/wise-k8s` | Same repo. Rulesets help, but one App/token with merge on that repo can still target `main`. Does not match “separate preview version of the repository.” |

### A — Extra repos under `sbwise01` (`wise-k8s-preview`, etc.)

Looser rulesets on those repos; live `wise-k8s` unchanged.

| Pros | Cons |
|------|------|
| No new GitHub account or forge | Preview merger identity is still in `sbwise01`. Easy to install the App on “all repos” and merge live `wise-k8s` |
| Same `gh` / GitHub App / Actions / Flux shape you already use | GitHub Apps on a **user** account generally **cannot create repos** — you provision each new preview repo (external request) |
| Private repos available | Same org/account blast radius as production Git (billing, SSO, tokens, Copilot, etc.) |

### B — Second GitHub **personal** account (preview only)

Dedicated App installed only on that account. Private repos.

| Pros | Cons |
|------|------|
| Live `sbwise01` never sees the preview App | You still **create each repo** (Apps on personal accounts generally cannot create repositories) unless you give agents a user PAT (wide blast radius on that account) |
| Private repos without a new forge | Second identity to maintain (2FA, billing if needed, App, rulesets) |
| Same GitHub PR / Actions / Flux workflow | Preview Git still lives on github.com |
| New preview app repos remain an external request (matches current tech req 2 for Git) | Promotion to live is a cross-account copy (preview repo → `sbwise01`) |

### C — Dedicated GitHub **Organization** (preview only)

Org used only for preview. App with create-repository, installed on all repos **in that org**.

| Pros | Cons |
|------|------|
| Agents can **create/delete** preview repos (`wise-k8s-preview`, preview `route53-ddns`, …) — Git repo standing-up is **not** an external request | Does **not** remove other external requests (router, AWS, DNS, Docker Hub, nodes) |
| Preview App never installed on `sbwise01` | You create the org, install the App, set org rulesets once |
| Same GitHub PR / Actions / Flux shape | Preview Git still on github.com; promotion is still a cross-account copy to `sbwise01` |
| “All repositories” is safe because the org contains only preview | Org permissions are powerful inside that org (agents can make a mess of *preview* Git; that is the point) |

### D — Self-hosted forge (e.g. Gitea) on the homelab

Private Git not on github.com. Flux `GitRepository` points at Gitea. Cursor/Grok’s GitHub App loop does not apply.

| Pros | Cons |
|------|------|
| Strongest privacy: preview code never on github.com | New forge: tokens, Flux source, no GitHub Actions (or you run Gitea Actions) |
| Can be LAN/VPN-only | Does not match current Grok Build / `wise-k8s-gh` / GitHub App workflow |
| Full control of users, rules, retention | Gitea itself is a **launched** (or new) cluster service to build and operate |
| Agents can create repos if you grant that | Promotion to live `sbwise01` is a **cross-forge** copy; CI/OIDC/Docker Hub would be redesigned for preview |

**Egress:** GitHub preview (B/C) still uses `github.com` / `api.github.com` — the **token** must be preview-only. Gitea is a **different hostname**, so default-deny can omit GitHub entirely.

### D′ — Where Gitea lives (not locked; think through)

If option D: the forge is either a **live platform service** or it dies with preview de-provision.

| Where | What it is | Survives project de-provision? | Pros | Cons |
|-------|------------|--------------------------------|------|------|
| **Live wise-k8s** (Fiber, Flux `main`) | Launched platform, same class as Keycloak | **Yes** | Agents are only HTTPS clients; you operate backup/upgrades; history survives | New live service to run; preview (Starlink) **egresses to live** Gitea; workers must never GitOps/wipe it |
| **Preview cluster** (Starlink, old nodes) | Not a launched homelab app | **No** (de-provision can delete the forge) | No extra live service; agents fully own it | Fights long-term Git memory; inner-cycle “de-provision” can lose the product’s git |
| **Dedicated always-on box** (not either kube) | Platform, not an app rollout | **Yes** | Isolation from both kubes | Extra machine and ops |

Git A–D and D′ parked for later.

### How this maps to “external resource requests”

| Need | A `sbwise01` extra repos | B second user | C preview org | D Gitea |
|------|--------------------------|---------------|---------------|---------|
| First preview `wise-k8s` repo | You | You | You (org + first repo or App creates it) | You (install Gitea) then maybe agents |
| Later preview app repos | You | You | **Agents** | **Agents** if permitted |
| Merge to preview | Agents (if App is repo-scoped correctly) | Agents | Agents | Agents |
| Merge to live `sbwise01/wise-k8s` | Never (you) | Never (you) | Never (you) | Never (you) |
