# OpenVPN authenticated with Keycloak

Remote access into the homelab LAN with **OpenVPN**, users signed in through the existing **Keycloak** realm (`wise-k8s` at `auth.home.bradandmarsha.com`). Former README To Do **#2**.

**Status:** Complete (2026-12-12). Phase 0 **A–F locked**. PR 1–4 merged and verified. **PR 5 skipped** (extra Keycloak users). Off-LAN Tunnelblick SSO to `vpn.home.bradandmarsha.com`; split tunnel to `192.168.40.0/24`; Kubernetes API reachable over the tunnel. Keycloak IdP is live ([`KEYCLOAK.md`](KEYCLOAK.md)). Public HTTPS edge is kgateway ([`GATEWAY_API_ROLLOUT.md`](GATEWAY_API_ROLLOUT.md)); OpenVPN is **not** HTTP and does not ride `HTTPRoute`.

**README:** [To Do #2](../README.md) complete 2026-12-12.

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
| 5 | VPN data plane | **MetalLB L2** `Service` `type: LoadBalancer`, pool **`home-pool`**, new VIP (not `.217`). WAN **UDP DNAT** on the home router to that VIP (PR 4). |
| 6 | OIDC callback | Public **HTTPRoute** on `gateway-public` (existing WAN TCP 443 + wildcard TLS). Hostname **`vpn-auth.home.bradandmarsha.com`**. |
| 7 | Tunnel | **Split tunnel** to `192.168.40.0/24` (and cluster Service CIDR only if a later phase needs it). |
| 8 | Replicas (v1) | **One** OpenVPN pod. Active/active VPN HA is a different design (shared tun/PKI, client reconnect). |
| 9 | Privileges | Pod needs **`NET_ADMIN`** and **`/dev/net/tun`**. Do not use `hostNetwork` unless MetalLB UDP is proven broken. |
| 10 | Secrets | SOPS (`alias/sops`) for OIDC client secret, tls-crypt/static key, and anything not issued by cert-manager. |
| 11 | Out of scope (v1) | Site-to-site; full-tunnel default route; site-to-cloud; replacing kgateway; exposing Kubernetes API as the only goal; self-service client portal. |
| 12 | Tunnel transport (**A**) | **UDP 1194**. Proved 2026-12-12 (see [UDP prove](#udp-prove-before-locking-a)). Not TCP. |
| 13 | MetalLB VIP (**B**) | MetalLB **allocates** from `home-pool` (`192.168.40.216–234`, skip `.217`). No `loadBalancerIP` pin. PR 4 types the Service `EXTERNAL-IP` into TP-Link (VIP is not a DHCP client). |
| 14 | Who may connect (**C**) | Realm role **`vpn`**, explicit grant. a-cruet users do not get VPN by default. User **brad** has it. Extra users (former PR 5) skipped for v1. |
| 15 | Server TLS (**D**) | cert-manager **DNS-01** `Certificate` in namespace `openvpn` for `vpn.home.bradandmarsha.com`. Do not mount `gateway-home-tls`. tls-crypt stays SOPS. OpenVPN reloads on Secret rotation (PR 3). |
| 16 | Client package (**E**) | **No `.ovpn` in git.** Profile shape in [Client profile](#client-profile-e). Real file (with tls-crypt) lives on the Mac / 1Password. |
| 17 | Images (**F**) | Digest-pin `linux/amd64`. OpenVPN **2.6.14** `docker.io/theohbrothers/docker-openvpn:2.6.14-alpine-3.22@sha256:a243de7adcdabceff3114b205bb44da520af42267a46ad3c0e685fbeaec43210`. oauth2 **2.3.4** `ghcr.io/jkroepke/openvpn-auth-oauth2:2.3.4@sha256:2ad9b35a86dcad8d947b147981dee9e7b073591bbf37eec10ca66c06efa98e08`. No live `HelmRelease`. |

---

## Conventions (match existing `wise-k8s` patterns)

| Item | Suggested value |
|------|-----------------|
| Namespace | `openvpn` |
| Keycloak client ID | `openvpn` (confidential, standard flow) |
| Callback hostname | `vpn-auth.home.bradandmarsha.com` |
| VPN DNS name (docs / profile `remote`) | `vpn.home.bradandmarsha.com` — **CNAME → apex** via external-dns on the OpenVPN **Service** (same as other public names). Do **not** add an HTTPRoute for `vpn.home` on `gateway-public`. |
| Public HTTPS | HTTPRoute → `gateway-public` `sectionName: https-wildcard` |
| Git layout | `iac/kustomize/openvpn/` (base + overlay), Keycloak client next to the other `KeycloakOIDCClient`s |
| Flux | New `Kustomization` `openvpn` with `dependsOn: kgateway` (callback route) and implicit Keycloak (OIDC must exist first — expand client before server) |
| Storage | Only if the chosen image needs a PVC for PKI; prefer emptyDir + Secret-mounted keys for v1 |
| Client profile | **Not in git** — [shape below](#client-profile-e); assemble on the Mac / 1Password |

---

## Expand / contract

| Phase | Repo | What |
|-------|------|------|
| **Expand** | `wise-k8s` | `KeycloakOIDCClient` `openvpn`, SOPS client secret, HTTPRoute for `vpn-auth` (Keycloak ignores unused clients). |
| **Migrate** | `wise-k8s` | OpenVPN Deployment + MetalLB Service + oauth2 sidecar; WAN UDP DNAT (router, documented, not Git). |
| **Contract** | — | None expected for v1. Do not remove Keycloak or gateway objects. |

Do not ship the VPN server before the OIDC client exists (Keycloak login would 400).

---

## Keycloak admin (console)

`KeycloakOIDCClient` does not express realm roles, user-role mapping, or default client scopes ([KEYCLOAK.md](KEYCLOAK.md) Phase 5.1 — same gap as `acruet` + `roles`). Do **not** re-import realm `wise-k8s`.

### Before LAN login (blocking)

| Step | Console |
|------|---------|
| 1 | Realm **`wise-k8s`** → Realm roles → Create role **`vpn`** |
| 2 | Users → (your user) → Role mapping → assign **`vpn`** |
| 3 | Clients → **`openvpn`** → Client scopes: built-in scope **`roles`** Assigned type **Default** (already true for this client) |
| 4 | Clients → **`openvpn`** → Client scopes → **`openvpn-dedicated`** → Mappers → **User Realm Role**. Token Claim Name **`roles`**, Multivalued On, **Add to ID token** On. **Scope** tab: **Full scope allowed** On (or assign realm role `vpn` explicitly) |

Without (4), Evaluate / live ID tokens have no `roles` claim. oauth2 `'vpn' in user.roles` then denies after a successful Keycloak login (Access denied). MFA is already on the realm browser flow — no extra client MFA.

Done 2026-12-12 for user `brad`.

### Extra users (PR 5 — skipped)

Assign **`vpn`** to additional users when needed. A realm user **without** `vpn` is denied a tunnel. Still console until a CR can own realm roles. Not required for v1 (2026-12-12).

---

## Home router (TP-Link AX3000)

Not Git. **Advanced → NAT Forwarding → Port Forwarding**. Service Name is a label — type it; do not pick HTTP/FTP.

| When | Action |
|------|--------|
| After UDP prove | **Both** UDP rules deleted (done 2026-12-12). Standing WAN then: **TCP 443 → `192.168.40.217` only**. |
| **PR 3** | **No router change.** LAN test used the MetalLB VIP, not WAN. |
| **PR 4 (done)** | Recreated **UDP 1194 → `192.168.40.216`**. Standing WAN: **TCP 443 → `.217`** and **UDP 1194 → `.216`**. Type the VIP; it is not a DHCP client. |

PR 4 rule:

| Field | Value |
|-------|--------|
| Service Name | `openvpn` (custom) |
| Device IP / Internal IP | OpenVPN Service **EXTERNAL-IP** |
| External Port | **1194** |
| Internal Port | **1194** |
| Protocol | **UDP** |

Do **not** recreate 41194. Leave **HTTPS** 443 → `.217`. If the ISP modem also NATs, forward UDP 1194 there too.

### DNS for `vpn.home.bradandmarsha.com` (manifests, PR 4)

This is **not** a hand-typed Route53 A to today’s WAN IP. That would go stale when [route53-ddns](https://github.com/sbwise01/wise-k8s/blob/main/iac/kustomize/route53-ddns/base/route53-ddns.yaml) updates the apex.

How public names work today ([`GATEWAY_API_ROLLOUT.md`](GATEWAY_API_ROLLOUT.md)):

| Name | GitOps source | Record |
|------|----------------|--------|
| `home.bradandmarsha.com` | `route53-ddns` Deployment | **A → current WAN** |
| `auth.home…`, `vpn-auth.home…`, flask, … | HTTPRoute on `gateway-public` (`external-dns.alpha.kubernetes.io/target: home.bradandmarsha.com` on the Gateway) | **CNAME → apex** (resolves to that WAN A) |
| Internal `*.home…` | HTTPRoute on `gateway-internal` (no target) | **A → `.236`** |

`vpn.home` is UDP, so it must **not** be an HTTPRoute on `gateway-public` (that would publish HTTPS to kgateway and invite Chrome coalescing). external-dns already has `--source=service`. PR 4 annotates the OpenVPN LoadBalancer Service:

```yaml
metadata:
  annotations:
    external-dns.alpha.kubernetes.io/hostname: vpn.home.bradandmarsha.com
    external-dns.alpha.kubernetes.io/target: home.bradandmarsha.com
```

That publishes **CNAME → apex**, same IPv4 as every other public hostname, without pinning a WAN address in git. Without `target`, `--source=service` would publish **A → MetalLB VIP** (`192.168.40.x`), which is useless off-LAN.

Do **not** git an `A` to `154.36.227.126` (or whatever WAN is this week).

---

## Client profile (E)

**Not checked in.** Assemble locally / 1Password. Dummy `auth-user-pass` + `setenv IV_SSO webauth` are required by [openvpn-auth-oauth2](https://github.com/jkroepke/openvpn-auth-oauth2/wiki/OpenVPN%20Username); the client must support webauth (OpenVPN 2.6+). Split-tunnel routes are **pushed by the server**.

tls-crypt is generated once in-cluster (`openvpn-tls-crypt`, key `tls-crypt.key`) until README To Do **#2** allows SOPS from the agent. The OIDC client secret is Reflector-mirrored from `keycloak` (`openvpn-oidc-client`). After first reconcile:

```bash
kubectl -n openvpn get secret openvpn-tls-crypt -o jsonpath='{.data.tls-crypt\.key}' | base64 -d
```

Put that block in the local `.ovpn` / 1Password. Do not commit it.

**PR 3 LAN (done):** `remote` was the OpenVPN Service EXTERNAL-IP (`192.168.40.216`). **PR 4 (done):** `remote vpn.home.bradandmarsha.com`. Keep `verify-x509-name vpn.home.bradandmarsha.com name`.

Working client: **Tunnelblick 4+** (OpenVPN 2.6/2.7 + webauth). OpenVPN Connect v3 (3.4.7 and 3.9.1) times out — no handshake on the VIP; treat as unsupported for this server until proven otherwise. `setenv CLIENT_CERT 0` is for Connect; Tunnelblick ignores it.

```ovpn
client
dev tun
nobind
resolv-retry infinite
remote vpn.home.bradandmarsha.com 1194 udp
explicit-exit-notify 1
data-ciphers AES-256-GCM
verify-x509-name vpn.home.bradandmarsha.com name
setenv IV_SSO webauth
setenv CLIENT_CERT 0
<auth-user-pass>
sso
sso
</auth-user-pass>
<ca>
# ISRG Root X1 (public); not a secret
</ca>
<tls-crypt>
# from cluster secret openvpn-tls-crypt / 1Password — never commit
</tls-crypt>
```

---

## PR series

Each row was merge → Flux reconcile → verify, one change at a time.

| PR | What | Verify |
|----|------|--------|
| **1** | This plan; README To Do **#2** points here | Docs only — merged |
| **2** | Keycloak client `openvpn` + SOPS secret + `vpn-auth` HTTPRoute | Merged — client Ready; HTTPS TLS OK; oauth2 was 503 |
| **3** | OpenVPN + openvpn-auth-oauth2, LAN only. **No WAN DNAT.** Keycloak: role `vpn`, dedicated mapper claim `roles` on ID token | Merged — Tunnelblick LAN SSO; VIP `192.168.40.216`; `ping 10.8.0.1` |
| **4** | TP-Link **UDP 1194 → `192.168.40.216`**; Service annotations **CNAME `vpn.home` → apex** | Merged — CNAME `home.bradandmarsha.com.`; off-LAN Tunnelblick from second ISP; oauth2 user `brad`; tun `10.8.0.2`; Kubernetes API over split tunnel |
| **5** | Additional users with realm role `vpn` | **Skipped** — not required for v1; grant later when needed |

---

## Phase 0 — complete (2026-12-12)

All of A–F are in [Locked decisions](#locked-decisions).

- [x] UDP 1194 vs TCP (A) — **UDP 1194**, proved 2026-12-12
- [x] Dynamic vs pinned MetalLB IP (B) — **allocate** from `home-pool`
- [x] Realm role `vpn` vs all realm users (C) — **role `vpn`**, explicit grant
- [x] Server cert source (D) — cert-manager DNS-01 in `openvpn` ns
- [x] Client package (E) — **no `.ovpn` in git**; Mac / 1Password
- [x] Upstream image/chart + digest pin (F) — OpenVPN 2.6.14 + oauth2 2.3.4 amd64 digests in Deployment
- [x] **UDP prove** ([below](#udp-prove-before-locking-a)) — both stages passed from off-LAN; cluster `udp-prove` deleted; **both TP-Link UDP rules dropped** (PR 4 recreated 1194)

---

## UDP prove (before locking A)

The TP-Link AX3000 UI can create a UDP virtual server. That is **not** evidence. Prove packets: router Status WAN IP is public, a listener sees the datagram, from a path that is **not** the homelab NAT. Hairpin from LAN to the WAN IP does not count.

**Sender:** phone **LTE** (Wi‑Fi off), a Mac on the **second ISP**, or a short-lived **EC2** box. The Mac must not be on TP-Link Wi‑Fi, ethernet to the homelab switch, or a VPN into the LAN. Confirm the sender’s public IPv4 (`curl -4s https://ifconfig.me`) is **not** the homelab WAN A.

### Result (2026-12-12) — **pass**, A = UDP 1194

| Stage | Path | Evidence |
|-------|------|----------|
| 1 | Second-ISP Mac `74.244.25.226` → WAN `154.36.227.126` UDP **41194** and **1194** | Both datagrams received on **wise-k8s-13** (`192.168.40.208`) |
| 2 | EC2 `18.222.79.230` → WAN UDP **1194** | Packet received on MetalLB VIP **`192.168.40.216`** and `udp-prove` pod (`socat` `UDP4-LISTEN`; plain `UDP-LISTEN` failed on netshoot v0.13) |

After the prove: `kubectl delete ns udp-prove`; **both** TP-Link UDP rules (**1194** and **41194**) dropped. Standing WAN forwards were then TCP **443** → `.217` only. **PR 4** recreated **UDP 1194 → OpenVPN Service EXTERNAL-IP** (type the VIP; it will not appear in TP-Link connected devices). Do not recreate 41194 unless A is re-proved.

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

Delete **both** TP-Link UDP rules. PR 4 recreated **1194 → OpenVPN VIP** only (server already listening). Do not leave `udp-prove` or a dangling 1194 forward to a reclaimed VIP.

---

## Risks

| Risk | Mitigation |
|------|------------|
| WAN UDP blocked or not forwarded | A locked UDP 1194 after [UDP prove](#udp-prove-before-locking-a); re-prove only if ISP or router NAT changes |
| Privileged tun pod | Dedicated namespace, no extra RBAC, NetworkPolicy if the cluster already uses them |
| OIDC cookie / header size | Already solved on `gateway-public` (`maxRequestHeadersKb: 128`) |
| Keycloak down ⇒ no new VPN logins | Existing tunnels keep working until renegotiation; treat Keycloak HA as a later KEYCLOAK.md phase, not a blocker for v1 VPN |
| `vpn.home` HTTPRoute on `gateway-public` | UDP hostname is **Service** CNAME→apex, not an HTTPRoute; `vpn-auth.home…` stays the only VPN HTTPRoute |
| Git-pinned A to a WAN IP | Stale when DDNS moves the apex; CNAME→apex follows `route53-ddns` |

---

## Verify (done)

```bash
kubectl -n openvpn get deploy,svc,pods,certificate
kubectl -n openvpn get svc openvpn   # EXTERNAL-IP in 192.168.40.216-234, ≠ .217
kubectl -n kgateway-system get httproute -A | grep vpn
curl -sI https://vpn-auth.home.bradandmarsha.com/   # not 503 once oauth2 is up
```

**LAN (PR 3, 2026-12-12):** Tunnelblick + Keycloak SSO to VIP `192.168.40.216`; `ping 10.8.0.1`.

**Off-LAN (PR 4, 2026-12-12):** TP-Link UDP 1194 → `192.168.40.216`; `dig +short CNAME vpn.home.bradandmarsha.com` → `home.bradandmarsha.com.`; Tunnelblick `remote vpn.home.bradandmarsha.com` from second ISP (`74.244.25.226`); oauth2 user `brad`; tun `10.8.0.2`; Kubernetes API over the split tunnel. ICMP to `.217` is not a prove (VIP does not answer ping); HTTP to envoy on `.217` did.

OpenVPN Connect v3 remains unsupported (timeout, no handshake).
