# OpenVPN authenticated with Keycloak

Remote access into the homelab LAN with **OpenVPN**, users signed in through the existing **Keycloak** realm (`wise-k8s` at `auth.home.bradandmarsha.com`). README To Do **#2**.

**Status:** Draft plan. **A** is locked (UDP 1194, proved 2026-12-12). Lock B–F in Phase 0 before manifests. Keycloak IdP is already live ([`KEYCLOAK.md`](KEYCLOAK.md)). Public HTTPS edge is kgateway ([`GATEWAY_API_ROLLOUT.md`](GATEWAY_API_ROLLOUT.md)); OpenVPN is **not** HTTP and does not ride `HTTPRoute`. WAN UDP forwards are **not** left in place after the prove; recreate **UDP 1194 → OpenVPN VIP** in PR 4.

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
| 12 | Tunnel transport (**A**) | **UDP 1194**. Proved 2026-12-12 (see [UDP prove](#udp-prove-before-locking-a)). Not TCP. |

---

## Open decisions (Phase 0)

Lock B–F in this PR’s review or a follow-up commit **before** manifests. **A** is done.

| # | Decision | Options (first is the recommendation) |
|---|---------|----------------------------------------|
| B | MetalLB VIP | Let MetalLB allocate from `home-pool` (`192.168.40.216–234`, skip `.217`). Pin only if you want the TP-Link Internal IP known before PR 3 apply. PR 4 types the Service `EXTERNAL-IP` into the router (VIP is not a DHCP client). |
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
| **4** | Recreate home-router **UDP 1194 → OpenVPN VIP** (prove rules were deleted); DNS `vpn.home…` A → WAN; optional VIP pin | From off-LAN: same connect path |
| **5** | Realm role `vpn` (if C stays explicit) + first real user | User without role is rejected; user with role gets a tunnel |

Do not start PRs 2+ until this plan merges and Phase 0 open decisions are locked.

---

## Phase 0 — lock leftovers

**Goal:** B, C, D, E, F in the [open decisions](#open-decisions-phase-0) table filled in this document. **A** is locked.

Checklist:

- [x] UDP 1194 vs TCP (A) — **UDP 1194**, proved 2026-12-12
- [ ] Dynamic vs pinned MetalLB IP (B)
- [ ] Realm role `vpn` vs all realm users (C)
- [ ] Server cert source (D)
- [ ] Single shared `.ovpn` vs per-user (E)
- [ ] Upstream image/chart + digest pin (F)
- [x] **UDP prove** ([below](#udp-prove-before-locking-a)) — both stages passed from off-LAN; cluster `udp-prove` deleted; **both TP-Link UDP rules dropped** (recreate 1194 in PR 4)

---

## UDP prove (before locking A)

The TP-Link AX3000 UI can create a UDP virtual server. That is **not** evidence. Prove packets: router Status WAN IP is public, a listener sees the datagram, from a path that is **not** the homelab NAT. Hairpin from LAN to the WAN IP does not count.

**Sender:** phone **LTE** (Wi‑Fi off), a Mac on the **second ISP**, or a short-lived **EC2** box. The Mac must not be on TP-Link Wi‑Fi, ethernet to the homelab switch, or a VPN into the LAN. Confirm the sender’s public IPv4 (`curl -4s https://ifconfig.me`) is **not** the homelab WAN A.

### Result (2026-12-12) — **pass**, A = UDP 1194

| Stage | Path | Evidence |
|-------|------|----------|
| 1 | Second-ISP Mac `74.244.25.226` → WAN `154.36.227.126` UDP **41194** and **1194** | Both datagrams received on **wise-k8s-13** (`192.168.40.208`) |
| 2 | EC2 `18.222.79.230` → WAN UDP **1194** | Packet received on MetalLB VIP **`192.168.40.216`** and `udp-prove` pod (`socat` `UDP4-LISTEN`; plain `UDP-LISTEN` failed on netshoot v0.13) |

After the prove: `kubectl delete ns udp-prove`; **both** TP-Link UDP rules (**1194** and **41194**) dropped. Standing WAN forwards are TCP **443** → `.217` only. **PR 4** recreates **UDP 1194 → OpenVPN Service EXTERNAL-IP** (type the VIP; it will not appear in TP-Link connected devices). Do not recreate 41194 unless A is re-proved.

Use **two ports** so an ISP filter on 1194 is visible:

| Port | Why |
|------|-----|
| UDP **41194** | Unlikely to be blocked. If this fails, the forward/NAT path is broken. |
| UDP **1194** | The OpenVPN port. If 41194 works and 1194 does not, ISP is filtering 1194 → lock A as TCP on a **second** VIP, not UDP. |

Delete the listener and both TP-Link rules after the test. This is not a GitOps app.

### Stage 1 — router + ISP (node LAN IP)

Proves DNAT to a real interface. Internal IP in TP-Link = a node address (for example `wise-k8s-13`).

On the node (or `kubectl debug`):

```bash
# public WAN (must match router Status, not 10/8 172.16/12 192.168/16)
curl -4s https://ifconfig.me; echo

sudo tcpdump -ni any -n udp port 41194 or udp port 1194
# other terminal:
nc -ul -p 41194
# and/or: nc -ul -p 1194
```

TP-Link: **Advanced → NAT Forwarding → Port Forwarding → Add**

| Field | 41194 rule | 1194 rule |
|-------|------------|-----------|
| Device IP / Internal IP | node LAN IP | same |
| External Port | 41194 | 1194 |
| Internal Port | 41194 | 1194 |
| Protocol | **UDP** | **UDP** |

From the off-LAN sender (homelab WAN A, not this machine’s IP):

```bash
WAN=…   # TP-Link Status WAN IP / route53-ddns A; not curl ifconfig.me on the Mac
# macOS python3 (BSD nc -u is unreliable):
python3 -c 'import socket,sys; w=sys.argv[1]; p=int(sys.argv[2])
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.sendto(b"prove\n",(w,p))' "$WAN" 41194
python3 -c 'import socket,sys; w=sys.argv[1]; p=int(sys.argv[2])
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.sendto(b"prove\n",(w,p))' "$WAN" 1194
```

**Pass:** tcpdump and `nc` show `prove-*`. **Fail 41194:** stop; modem double-NAT or WAN is not public. **Fail 1194 only:** ISP port filter.

### Stage 2 — MetalLB VIP (the OpenVPN path)

Proves the router will forward to an IP that is **not** a DHCP client (MetalLB ARP). Skip until Stage 1 passes.

```bash
kubectl create ns udp-prove
kubectl -n udp-prove run echo --image=nicolaka/netshoot:v0.13 --restart=Never \
  --command -- socat -u UDP4-LISTEN:1194,reuseaddr,fork STDOUT
kubectl -n udp-prove expose pod echo --name=echo --port=1194 --protocol=UDP --type=LoadBalancer
kubectl -n udp-prove annotate svc echo metallb.io/address-pool=home-pool
kubectl -n udp-prove get svc echo -w   # wait for EXTERNAL-IP in 192.168.40.216-234, ≠ .217
```

Point the TP-Link **1194** rule Internal IP at that **EXTERNAL-IP**. Repeat the off-LAN send to WAN:1194. On a node:

```bash
sudo tcpdump -ni any -n udp port 1194
kubectl -n udp-prove logs echo
```

**Pass:** packet hits the VIP **and** the pod. Then lock A = UDP 1194.

```bash
kubectl delete ns udp-prove
```

Delete **both** TP-Link UDP rules. Recreate **1194 → OpenVPN VIP** in PR 4 only (server already listening). Do not leave `udp-prove` or a dangling 1194 forward to a reclaimed VIP.

---

## Risks

| Risk | Mitigation |
|------|------------|
| WAN UDP blocked or not forwarded | A locked UDP 1194 after [UDP prove](#udp-prove-before-locking-a); re-prove only if ISP or router NAT changes |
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
