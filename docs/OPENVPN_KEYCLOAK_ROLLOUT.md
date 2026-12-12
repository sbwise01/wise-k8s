# OpenVPN authenticated with Keycloak

Remote access into the homelab LAN with **OpenVPN**, users signed in through the existing **Keycloak** realm (`wise-k8s` at `auth.home.bradandmarsha.com`). README To Do **#2**.

**Status:** Draft plan. Lock remaining decisions in Phase 0 before manifests. Keycloak IdP is already live ([`KEYCLOAK.md`](KEYCLOAK.md)). Public HTTPS edge is kgateway ([`GATEWAY_API_ROLLOUT.md`](GATEWAY_API_ROLLOUT.md)); OpenVPN is **not** HTTP and does not ride `HTTPRoute`.

**README:** [To Do #2](../README.md)

---

## Why this shape

Keycloak already does browser SSO (a-cruet, MFA). OpenVPN has no native OIDC. The current homelab-fit is:

- **OpenVPN 2.6** server in-cluster (community, not Access Server).
- **[openvpn-auth-oauth2](https://github.com/jkroepke/openvpn-auth-oauth2)** next to the server: deferred auth over the OpenVPN management interface; the client opens a browser, Keycloak runs the existing login/MFA, then the tunnel continues.
- Two data paths: **UDP VPN** on a MetalLB VIP, **HTTPS OIDC callback** on `gateway-public` (WAN TCP 443, already working).

WireGuard, Tailscale, Pritunl, and OpenVPN Access Server are **out of scope** unless Phase 0 changes the protocol decision.

---

## Architecture target

```text
Internet
    │
    ├── WAN UDP 1194  ──DNAT──►  MetalLB VIP (home-pool, new)
    │                                 └── Service UDP 1194
    │                                       └── OpenVPN server (tun, NET_ADMIN)
    │                                             │  management socket
    │                                             ▼
    └── WAN TCP 443  ──DNAT──►  gateway-public 192.168.40.217
                                      ├── auth.home.bradandmarsha.com  → Keycloak
                                      └── vpn-auth.home.bradandmarsha.com
                                            └── openvpn-auth-oauth2 callback

Client                          wise-k8s realm
  OpenVPN profile  ──UDP──►  server
  browser SSO      ──OIDC──► Keycloak (confidential client `openvpn`)
```

After connect, the client should reach **LAN `192.168.40.0/24`** (split tunnel). Full-tunnel internet via the cluster is not the v1 goal.

kgateway cannot terminate OpenVPN. Do not put UDP 1194 on `gateway-public` (`.217` is TCP 443 only).

---

## Locked decisions

| # | Decision | Choice |
|---|----------|--------|
| 1 | Protocol | **OpenVPN** (community 2.6+). Not WireGuard / Tailscale / Access Server for v1. |
| 2 | Identity | Existing Keycloak realm **`wise-k8s`**, hostname **`auth.home.bradandmarsha.com`**. No second IdP. |
| 3 | Auth mechanism | **openvpn-auth-oauth2** (browser OIDC + Keycloak MFA). Not LDAP, RADIUS, or static username/password. |
| 4 | Install model | GitOps in `wise-k8s` — **vendored YAML** + kustomize + Flux. **No** live `HelmRelease`. Same pattern as kgateway / ARC. |
| 5 | VPN data plane | **MetalLB L2** `Service` `type: LoadBalancer`, pool **`home-pool`**, new VIP (not `.217`). WAN **UDP DNAT** on the home router to that VIP. |
| 6 | OIDC callback | Public **HTTPRoute** on `gateway-public` (existing WAN TCP 443 + wildcard TLS). Hostname **`vpn-auth.home.bradandmarsha.com`**. |
| 7 | Tunnel | **Split tunnel** to `192.168.40.0/24` (and cluster Service CIDR only if a later phase needs it). |
| 8 | Replicas (v1) | **One** OpenVPN pod. Active/active VPN HA is a different design (shared tun/PKI, client reconnect). |
| 9 | Privileges | Pod needs **`NET_ADMIN`** and **`/dev/net/tun`**. Do not use `hostNetwork` unless MetalLB UDP is proven broken. |
| 10 | Secrets | SOPS (`alias/sops`) for OIDC client secret, tls-crypt/static key, and anything not issued by cert-manager. |
| 11 | Out of scope (v1) | Site-to-site; full-tunnel default route; site-to-cloud; replacing kgateway; exposing Kubernetes API as the only goal; self-service client portal. |

---

## Open decisions (Phase 0)

Lock these in this PR’s review or a follow-up commit **before** manifests.

| # | Decision | Options (first is the recommendation) |
|---|---------|----------------------------------------|
| A | UDP vs TCP for the tunnel | **UDP 1194** (normal OpenVPN). TCP 443 would fight kgateway unless it uses a **different** VIP; TCP-over-TCP is a last resort for broken UDP paths. |
| B | MetalLB VIP | Let MetalLB allocate from `home-pool` (`192.168.40.216–234`, skip `.217`). Pin a specific address only if the router DNAT needs a stable IP before first apply. |
| C | Who may connect | New realm role **`vpn`** (explicit grant). Alternative: any user in `wise-k8s`. a-cruet applicants should **not** get VPN by default (Keycloak self-registration is already off). |
| D | Server TLS | cert-manager DNS-01 cert for the VPN hostname vs OpenVPN-managed PKI. Callback hostname already has platform wildcard TLS; the **UDP server cert** is separate. |
| E | Client package | Checked-in `.ovpn` template (no embedded user cert; OIDC supplies identity) vs generated per user. Recommendation: **one** shared profile + OIDC. |
| F | Image / chart | Pin a specific OpenVPN + oauth2 image pair at vendor time (digest, like ARC runners). Exact upstream TBD in Phase 2. |

---

## Conventions (match existing `wise-k8s` patterns)

| Item | Suggested value |
|------|-----------------|
| Namespace | `openvpn` |
| Keycloak client ID | `openvpn` (confidential, standard flow) |
| Callback hostname | `vpn-auth.home.bradandmarsha.com` |
| VPN DNS name (docs / profile `remote`) | `vpn.home.bradandmarsha.com` — **A record to WAN IP** (UDP is not a CNAME-to-apex HTTP path). Do not point this at `gateway-public`. |
| Public HTTPS | HTTPRoute → `gateway-public` `sectionName: https-wildcard` |
| Git layout | `iac/kustomize/openvpn/` (base + overlay), Keycloak client next to the other `KeycloakOIDCClient`s |
| Flux | New `Kustomization` `openvpn` with `dependsOn: kgateway` (callback route) and implicit Keycloak (OIDC must exist first — expand client before server) |
| Storage | Only if the chosen image needs a PVC for PKI; prefer emptyDir + Secret-mounted keys for v1 |

---

## Expand / contract

| Phase | Repo | What |
|-------|------|------|
| **Expand** | `wise-k8s` | `KeycloakOIDCClient` `openvpn`, SOPS client secret, HTTPRoute for `vpn-auth` (Keycloak ignores unused clients). |
| **Migrate** | `wise-k8s` | OpenVPN Deployment + MetalLB Service + oauth2 sidecar; WAN UDP DNAT (router, documented, not Git). |
| **Contract** | — | None expected for v1. Do not remove Keycloak or gateway objects. |

Do not ship the VPN server before the OIDC client exists (Keycloak login would 400).

---

## PR series (after this plan merges)

Each row is merge → Flux reconcile → verify, one change at a time.

| PR | What | Verify |
|----|------|--------|
| **1 (this)** | This plan; README To Do **#2** points here | Docs only |
| **2** | Keycloak client `openvpn` + SOPS secret + `vpn-auth` HTTPRoute | Client appears in realm; `https://vpn-auth.home.bradandmarsha.com` TLS OK (oauth2 may 404 until PR 3) |
| **3** | OpenVPN + openvpn-auth-oauth2, LAN-only test (no WAN DNAT yet) | From LAN: connect with profile aimed at MetalLB VIP; Keycloak login; ping a LAN host |
| **4** | Docs for home-router **UDP DNAT**; DNS `vpn.home…` A → WAN; optional VIP pin | From off-LAN: same connect path |
| **5** | Realm role `vpn` (if C stays explicit) + first real user | User without role is rejected; user with role gets a tunnel |

Do not start PRs 2+ until this plan merges and Phase 0 open decisions are locked.

---

## Phase 0 — lock leftovers

**Goal:** A, B, C, D, E, F in the [open decisions](#open-decisions-phase-0) table filled in this document.

Checklist:

- [ ] UDP 1194 vs TCP (A)
- [ ] Dynamic vs pinned MetalLB IP (B)
- [ ] Realm role `vpn` vs all realm users (C)
- [ ] Server cert source (D)
- [ ] Single shared `.ovpn` vs per-user (E)
- [ ] Upstream image/chart + digest pin (F)
- [ ] Confirm home router can DNAT **UDP** (today WAN is TCP 443 only)

---

## Risks

| Risk | Mitigation |
|------|------------|
| WAN UDP blocked or not forwarded | LAN-first (PR 3); TCP 443 on a **second** VIP only if UDP is proven dead |
| Privileged tun pod | Dedicated namespace, no extra RBAC, NetworkPolicy if the cluster already uses them |
| OIDC cookie / header size | Already solved on `gateway-public` (`maxRequestHeadersKb: 128`) |
| Keycloak down ⇒ no new VPN logins | Existing tunnels keep working until renegotiation; treat Keycloak HA as a later KEYCLOAK.md phase, not a blocker for v1 VPN |
| Split-brain if `vpn.home…` is a CNAME to apex used for HTTPS coalescing | Use a **WAN A record** for the UDP endpoint; keep `vpn-auth.home…` as CNAME like other HTTP apps |

---

## Verify (after PR 3+)

```bash
kubectl -n openvpn get deploy,svc,pods
kubectl -n kgateway-system get httproute -A | grep vpn
# From a client with the profile: openvpn --config …  then:
ping 192.168.40.217   # gateway-public VIP on LAN
```

Off-LAN verify waits for PR 4 (router UDP DNAT).
