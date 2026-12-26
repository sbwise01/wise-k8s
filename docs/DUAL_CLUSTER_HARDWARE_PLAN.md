# Dual cluster hardware plan

## Summary
In order to support the plan described in ./AGENT_ORCHESTRATION_FOR_LONG_HORIZON.md, this plan will describe the targeted hardware and equipment to purchase, install, and migrate existing wise-k8s homelab workloads to.

## Required Analysis

Snapshot: **2026-12-20** from the live cluster (`kubectl` node capacity, kubelet `stats/summary`, Rook toolbox `ceph`). Metrics Server is not installed (`kubectl top` unavailable). Numbers below are that instant, not a 7-day Prometheus average.

Live kube sees **seven** nodes. **Useful capacity is the four i9-class machines (`wise-k8s-10`–`13`).** `wise-k8s-1`–`3` are last-gen **Zima** boards from the original homelab start; they were too constrained for Rook and were rejoined only to use the hardware. They are **add-ons**, not part of cluster capacity planning, live sizing, or the preview cluster after cutover.

The locked orchestration line “today’s three nodes become preview” maps to **today’s useful nodes `10`–`13` (four boxes, one of which is control-plane-only)**, not the Zimas. Count is four, not three.

### 1. Current hardware specs

Two classes, all Ubuntu 24.04.4, kubelet **v1.37.0**, containerd **2.2.1**, amd64.

| Node | Role | LAN | CPU (kube) | RAM capacity | OS disk (capacity) | Age |
|------|------|-----|------------|--------------|--------------------|-----|
| `wise-k8s-10` | sole **control-plane** | 192.168.40.205 | 16 | 31.1 GiB | **NVMe 1 TB** (`nvme0n1`, G932EQ 1T); root LV **100 GiB** (kube 98 GiB) | 208d |
| `wise-k8s-11` | worker + 2 OSDs | 192.168.40.206 | 16 | 31.1 GiB | **NVMe 1 TB** (G932EQ 1T); root LV **100 GiB**; **~851 GiB VG free** | 208d |
| `wise-k8s-12` | worker + 2 OSDs | 192.168.40.207 | 16 | 31.1 GiB | **NVMe 1 TB** (G932E1Q 1T); root LV **100 GiB**; **~851 GiB VG free** | 208d |
| `wise-k8s-13` | worker + 2 OSDs | 192.168.40.208 | 16 | 31.1 GiB | **NVMe 1 TB** (G932EQ 1T); root LV **100 GiB**; **~851 GiB VG free** | 208d |
| `wise-k8s-1` | **Zima add-on** (DaemonSets only) | 192.168.40.121 | 2 | 1.77 GiB | 13.3 GiB | 106d |
| `wise-k8s-2` | **Zima add-on** (DaemonSets only) | 192.168.40.122 | 2 | 1.77 GiB | 12.7 GiB | 106d |
| `wise-k8s-3` | **Zima add-on** (DaemonSets only) | 192.168.40.123 | 2 | 1.77 GiB | 12.7 GiB | 106d |

**Useful capacity (`10`–`13` only):** 64 CPU, ~124 GiB RAM, 6 OSDs / 27 TiB raw HDD.  
**Add-on Zimas (`1`–`3`):** 6 CPU, ~5.3 GiB RAM, no OSDs — **excluded** from live/preview sizing.

**CPU model (OSD nodes 11–13, from `ceph osd metadata`):** 11th Gen Intel Core **i9-11900H** @ 2.50 GHz (8c/16t laptop H-series; kube reports 16 CPU). Node **10** has the same kube CPU/RAM/OS-disk profile and age, but no OSDs, so the i9-11900H string is **inferred, not proven**. Nodes **1–3** are last-gen **Zima** boards (exact SKU not recorded here).

**Rook/OSD disks (USB HDD, not internal SATA/NVMe):** `useAllNodes: true` / `useAllDevices: true`. OSDs exist only on 11–13 (two 5 TB USB disks each). Node 10 has no extra block devices Rook claimed.

| OSD | Host | Device | Identity | Bus | Size |
|-----|------|--------|----------|-----|------|
| 0 | wise-k8s-11 | `/dev/sdb` | Seagate Portable `NT3D8R7K` | USB (`pci-0000:00:14.0-usb-0:4`) | 4.55 TiB |
| 3 | wise-k8s-11 | `/dev/sda` | Seagate Portable `NT3D4BKL` | USB (`…usb-0:1`) | 4.55 TiB |
| 1 | wise-k8s-12 | `/dev/sda` | Seagate Portable `NT3D8NVJ` | USB (`…usb-0:4`) | 4.55 TiB |
| 4 | wise-k8s-12 | `/dev/sdb` | WDC `WD50NDZW-11BCSS0` `WD-WXJ2DA5J6X4E` | USB (`…usb-0:1`) | 4.55 TiB |
| 2 | wise-k8s-13 | `/dev/sda` | Seagate Portable `NT3D8R82` | USB (`…usb-0:4`) | 4.55 TiB |
| 5 | wise-k8s-13 | `/dev/sdb` | WDC `WD50NDZW-11BCSS0` `WD-WXJ2DA5J6CYC` | USB (`…usb-0:1`) | 4.55 TiB |

Crush class is **hdd** for all six. Ceph **v19.2.3** (Squid), Rook **v1.19.5**.

**NIC speed:** not collected this pass (Prometheus query not completed). LAN is `192.168.40.0/24` behind the TP-Link AX3000.

**Observed Rook bottleneck (locked, from first setup):** **network**, not USB. Replica 3 plus **two OSDs per node** sharing one NIC cut per-OSD write rate. USB 3.0 was **not** the write limiter (two HDDs can exceed 1 GbE). The 10/20 GbE live target is that replication fabric, not a USB replacement.

**Nodes 1–3 (locked):** last-gen Zima boards. Original cluster hardware; too constrained for Rook. Rejoined to “use them.” DaemonSets only today (Cilium, kube-proxy, MetalLB speaker, node-exporter). **Not useful capacity. Not preview compute after cutover.** They may keep running leftover DaemonSet/L2-speaker work wherever they are plugged in; they do not change the buy.

### 2. Current utilization

#### a. CPU

Idle. Requests are also tiny because most pods (including OSDs) set little or no CPU request.

| Node | Allocatable CPU | Requests | Instant usage (kubelet) | % of allocatable |
|------|-----------------|----------|-------------------------|------------------|
| wise-k8s-1 | 2 | 100m (5%) | 0.19 | 10% |
| wise-k8s-2 | 2 | 100m (5%) | 0.15 | 7% |
| wise-k8s-3 | 2 | 100m (5%) | 0.16 | 8% |
| wise-k8s-10 | 16 | 850m (5%) | 0.17 | 1% |
| wise-k8s-11 | 16 | 510m (3%) | 0.25 | 2% |
| wise-k8s-12 | 16 | 1240m (8%) | 0.29 | 2% |
| wise-k8s-13 | 16 | 1 (6%) | 0.23 | 1% |

Do **not** size the new live cluster from this CPU snapshot. Headroom is large; RAM and USB Ceph are the constraints. A busy Plex transcode or ARC DinD Maven build would not show up here.

#### b. RAM

This is the live-cluster pressure. OSD workers are mixed **apps + two USB OSDs** with **no OSD memory requests** in the CephCluster CR, so kube requests look fine while working set is not.

| Node | Allocatable RAM | Requests | Working set | Available (kubelet) | Working set / allocatable |
|------|-----------------|----------|-------------|---------------------|---------------------------|
| wise-k8s-1 | 1.67 GiB | 10Mi | 474 MiB | 1.31 GiB | 28% |
| wise-k8s-2 | 1.67 GiB | 10Mi | 390 MiB | 1.39 GiB | 23% |
| wise-k8s-3 | 1.67 GiB | 10Mi | 488 MiB | 1.29 GiB | 29% |
| wise-k8s-10 | 31.0 GiB | 180Mi | 3.8 GiB | 27.3 GiB | 12% |
| wise-k8s-11 | 31.0 GiB | 4.4 GiB (14%) | 25.7 GiB | 5.4 GiB | **83%** |
| wise-k8s-12 | 31.0 GiB | 3.3 GiB (10%) | 26.2 GiB | 4.9 GiB | **84%** |
| wise-k8s-13 | 31.0 GiB | 4.8 GiB (15%) | 25.6 GiB | 5.5 GiB | **83%** |

Control-plane node 10 is comfortable (control-plane only, no OSDs, 11 running pods). Nodes 11–13 each run 30–44 pods **and** two OSDs; ~5 GiB free is the live RAM margin.

**Who uses that RAM (kubelet working set, 2026-12-20, same snapshot class):** almost all of the 83–84% is **Rook/Ceph**, not apps. Each of 11–13: **~22–24 GiB rook-ceph** vs **~2 GiB other pods**. Two OSDs per node are **~10–11 GiB each**. Mon/mgr add ~0.5–1.6 GiB on whichever node has them. CSI is tens of MiB.

**Not because `osd_memory_target` is missing.** Live: `osd_memory_target=4Gi` (Ceph default), `osd_memory_target_autotune=false` (Rook, not cephadm), `bluestore_cache_autotune=true`. osd.0 heap is still **~10.7 GiB** physical (`tcmalloc` 9.5 GiB in-use + ~1 GiB freelist). Mempool **~5.3 GiB**, mostly BlueStore metadata that does not shrink with the 4 GiB target (`bluestore_blob` 2.2 GiB, `cache_other` 1.5 GiB, extents/onodes). That extra RAM **is** cache for HDD: random onode/blob reads stay in RAM instead of USB HDD. Ceph’s own HDD guidance is **≥6 GiB** target to avoid slow requests; 4 GiB is the cost/perf default, not a hard cap. Setting the key to 4 GiB again would not drop RSS to 4 GiB. A kube memory **limit** at 4 GiB would OOM the OSD. The mixed-node problem is **scheduler-invisible** OSD RSS (no OSD requests in the CephCluster CR), not a forgotten config knob.

| Node | Node wset | rook-ceph | of which 2× OSD | other apps |
|------|-----------|-----------|-----------------|------------|
| wise-k8s-11 | 25.9 GiB | 23.9 GiB (**92%**) | 10.8 + 10.5 | 1.7 GiB |
| wise-k8s-12 | 25.7 GiB | 23.1 GiB (**90%**) | 10.7 + 10.2 | 2.3 GiB |
| wise-k8s-13 | 25.1 GiB | 22.5 GiB (**90%**) | 11.1 + 10.1 | 1.9 GiB |

Isolating OSDs to 2U data nodes **does not shrink Ceph RAM** — it **moves** ~11 GiB per OSD onto those boxes. That is still a plus for apps: 11–13 stop competing with BlueStore. Each of those nodes goes from **~5 GiB free / 83–84% wset** to roughly **node-10-class** (~3.8 GiB wset / ~27 GiB free on 31 GiB), plus whatever apps actually grow into. Today apps only use **~2 GiB** per OSD worker because they are squeezed; the recovered **~22–24 GiB/node** is headroom (Plex transcode, ARC DinD, more pods), not a current working set that vanishes.

Plan storage RAM from **observed ~10 GiB/OSD on these HDDs**, not from the 4 GiB default: **`N_OSD × ~10 GiB + mon/mgr ~2 GiB + kubelet ~2 GiB`**. On dedicated 2U boxes, **raise** `osd_memory_target` to **6–8 GiB** (HDD recommendation) so autotune keeps useful cache instead of fighting a 4 GiB target it already misses. Day-one 1 OSD/host: **16 GiB** is the floor (Ceph wants ~2× target headroom); **32 GiB** for 2–3 OSDs later. Do not kube-limit OSDs to 4 GiB. H-series CPU is still overkill. Keep **32 GiB on compute** — that is now the app pool.

#### c. Ceph / Rook storage

| | |
|--|--|
| Health | **HEALTH_ERR** since 2026-11-15: 1 scrub error, 1 PG `active+clean+inconsistent` (`OSD_SCRUB_ERRORS`, `PG_DAMAGED`) |
| OSDs | 6 up/in, 3 mons (b,c,d), 2 mgrs |
| Raw | **27 TiB** total, **9.3 TiB** used, **18 TiB** avail, **34%** raw used |
| Pool `kubernetes` | RBD, **replica 3** / min_size 2, 128 PGs |
| Logical stored | **3.1 TiB** (819.68k objects) → 9.3 TiB raw (3×) |
| Pool max avail | **5.3 TiB** more logical before replica-3 fills |

PVCs (all `csi-rbd-sc` → pool `kubernetes`, Retain):

| Claim | Size | Notes |
|-------|------|--------|
| `default/plex-media-pvc` | **9 TiB** | **3.08 TiB used (35%)** on `/plexmedia` 2026-12-20; this *is* the 3.1 TiB cluster logical stored |
| `default/plex-config-pvc` | 32 GiB | **9.1 GiB used (30%)** on `/config` |
| `default/plex-transcode-pvc` | 32 GiB | empty (~40 KiB) |
| `acruet-cnpg/acruet-db-{1,2,3}` | 3×20 GiB | |
| `monitoring/prometheus-…` | 20 GiB | |
| `keycloak-cnpg/keycloak-db-{1,2,3}` | 3×5 GiB | |
| `default/media-pvc` | 5 GiB | |
| `plex-cnpg/plex-db-{1,2,3}` | 3×2 GiB | |
| `default/flask-hello-world-pvc` | 1 GiB | |
| `default/aws-iam-oidc-pvc` | 50 MiB | |
| **Provisioned total** | **~9.17 TiB** | |

If `plex-media-pvc` ever filled at replica 3, raw need would be ~27 TiB — essentially **100% of today’s raw cluster**. Pool max-avail 5.3 TiB already cannot absorb a full 9 TiB media volume. Sizing live “capacity needs plus 100%” has to pick **used (3.1 TiB)** vs **provisioned (9.17 TiB)** as the need; they differ by ~3×.

OS disk (ephemeral) is separate: **10–13 are the same NVMe layout** — 1 TB `nvme0n1`, 100 GiB root LV, **~851 GiB unused** in `ubuntu-vg`. Root use 2026-12-20: 10 kube 98 GiB; 11 **46%**, 12 **44%**, 13 **59%**. Nodes 1–3 are ~50% of 13 GiB root — tight for image pulls, irrelevant to Ceph.

**Leftover NVMe is not for the live hardware buy.** Live etcd / worker scratch / BlueStore DB/WAL go on **new** CP, **new** workers, and **2U data nodes**. Do not hold VG free on 10–13 for that.

Which leftover belongs to which cluster:

| Node | After cutover | That ~850 GiB is |
|------|---------------|------------------|
| `10` | **Stays live** as a worker (not replaced) | Live worker root/scratch. Size it for that. |
| `11`–`13` | **Preview**, not discarded | Preview root + optional USB-OSD `metadataDevice`. Not live WAL. |

**Grow root now (this cluster, before cutover):** not an emergency. Kubelet 2026-12-20: 10 **17%**, 11 **43%**, 12 **41%**, 13 **55%** of 105 GiB; eviction `nodefs` 10% / `imagefs` 15%; 13 still ~47 GiB free. Growing **11–13** is for **today’s** images/DinD, and they take that LV to preview — you can grow **large** (even most of the VG) if you do not care about carving USB-OSD DB/WAL later. **`10`:** same grow is live-worker disk; skip until it is a worker if you want, or grow now — it is not “wasted on a box you will throw away.” Online `lvextend` + `resize2fs`.

| Use | Verdict |
|-----|---------|
| **Grow root LV** | **Yes if you want headroom now.** Not reserved for the new 2U/CP. |
| **Local scratch** on **`10` + 2 new workers** | Live. New workers: partition at install. `10`: leftover VG. |
| **Preview (11–13) USB-OSD `metadataDevice`** | Optional after they are preview. Only reason **not** to fill 11–13 root to 950 GiB. |
| Ceph **data** OSDs on these NVMes | **No.** |
| CNPG / Keycloak / Plex **media** local | **No.** RBD replica 3. |
| Ceph cache tier | **No.** |

### Gaps (still useful before buying)

- **NIC link speed / current switch** (1G vs already-something-else) — needed to scope the 10/20 GbE buy, not just nodes.
- **7-day CPU/RAM** from Grafana (`grafana-dashboard.home.bradandmarsha.com`) — this snapshot is idle.
- **CPU/board for node 10** (likely same i9-11900H as 11–13).
- **Preview after live cutover** is **`11`–`13`** (USB OSD workers), not the Zimas. **`wise-k8s-10` stays live** as a worker. Preview CP is stacked on one of 11–13 (or a leftover) — not a fourth i9.
- Repair the inconsistent PG **before** a Ceph migration; HEALTH_ERR is unrelated to the buy but is a migrate-time risk.

### OSD layout — constraints vs still open

**Live data-node form is locked.** Board/NIC/HDD SKUs and 10 vs 20 GbE on compute are still open.

**Locked (from current cluster + live targets):**

- Live OSDs run on **dedicated storage nodes**, tainted so app pods cannot land there. CSI *clients* still run on compute (RBD mount).
- Those nodes are **not** i9-11900H-class. Today’s USB HDDs do not justify that CPU; RAM on storage is for BlueStore/cache. Compute keeps the 32 GiB (and i9 if kept) as **app RAM** — dedicated storage is the plus that stops Rook eating ~22–24 GiB/node of it.
- Live OSDs are **new hardware** after the 10/20 GbE cutover. Today’s `11`–`13` USB OSDs move with those boxes to **preview**, not stay as live Ceph.
- Zimas are never OSD nodes.
- Keep **host** as the failure domain. That means **≥3 OSD hosts** if the data pool stays replica 3 (today: 3 hosts × 2 OSDs).
- `useAllNodes: true` / `useAllDevices: true` is the current accident that mixed apps and disks; live must **name** storage nodes and devices.
- **3 OSD hosts** locked for replica 3. **3 compute nodes as OSD hosts is not** the live layout (RAM mix, target 2). USB 3.0 is **not** why writes were slow.
- **Live worker compute: 3 schedulable workers**, i9-class / 32 GiB. **Reuse `wise-k8s-10` + buy 2 more of that class** (not half-size). Not 2 workers (CNPG 3-instance would stack). Not 4 for capacity. Today `10` is **not** a worker (`control-plane:NoSchedule`); it becomes one after CP moves off. Untaint; add 10/20 GbE with the live fabric. 11–13 + USB OSDs → **preview**.
- **Dedicated live CP: mini PC like `10` at ~½ CPU and ~½ RAM.** **~8 kube CPUs / 16 GiB / NVMe or SSD boot.** Node 10 today: **~4.0 GiB** wset / **~1% CPU** (apiserver **~2.2 GiB**, etcd **~106 MiB**). Do **not** buy a fourth i9/32 GiB for CP. Do **not** use the half-size SKU as workers. **NVMe layout (do not copy `10`):** today 1 TB NVMe with a **100 GiB** root LV; ~850 GiB VG unused. New CP: **allocate the full NVMe** — dedicated **etcd partition** (or etcd data dir on that space), not a tiny LV with dormant extents. etcd belongs on the NVMe; unused flash does not.
  - Live bulk OSDs are **SATA HDD only**. SSD and NVMe are **rejected** for high-volume data (wrong match). Boot disks may still be SSD; that is not Ceph capacity.
  - **Live data nodes:** **3 × 2U Mini-ITX/mATX rack chassis**, **17.7" / 450 mm** deep (RackChoice [B0CC2ZMC7M](https://www.amazon.com/RackChoice-MicroATX-Mini-ITX-Rackmount-Chassis/dp/B0CC2ZMC7M)). Not the 15.7" short SKU. Sysracks shelf/cabinet is **24" deep** — two 2U chassis front-and-back on one shelf is impossible (15.7+15.7 > 24). Each 2U occupies its own 2U of rails and uses 17.7" of the ~20" behind the rails (~2.3" for rear cables). HDDs **in the chassis**. ATX PSU = 12V. One chassis = one OSD host. USB 6×5 TB stays on preview (`11`–`13`) only.
  - **Expansion model (why Rook):** day-one **1 × ~8 TB HDD per 2U** (used+100% floor). Empty 3.5" bays for **+1–2 HDDs per host** later. Board **≥3 SATA**; 9/7 bays are holes, not controllers. One PCIe = **10G NIC**, not an HBA. Add disks **across all three hosts**.
  - USB 3.0 off live is **reliability**, not the old write limiter. Writes were NIC-bound. After 10/20 GbE, HDD **platters** are the OSD write ceiling. 10G is enough for HDD OSDs; 20G is a compute question.

**Not locked (these change the bill of materials):**

| Fork | Why it blocks layout |
|------|----------------------|
| **Need: used 3.1 TiB vs provisioned ~9.2 TiB** | **Initial buy is used+100% floor.** Growing toward the 9 TiB Plex quota is **add HDDs later**, not a day-one disk class. |
| **Does Plex media stay on RBD replica 3?** | Still yes unless revisited. Filling that PVC is incremental HDD, not SSD/NVMe. |
| **Replica 3 vs erasure coding** | EC 4+2 (or similar) needs **≥6 OSD hosts** (or more disks with a different crush rule) and less raw for the same logical size. Do not assume 3 storage nodes if EC. |
| **Disk class / bus** | **Locked:** live = SATA HDD **in the 2U chassis**. USB HDD = preview only. SSD/NVMe bulk OSDs **rejected**. External DAS/cage **not** the live data-node form. |
| **Data-node chassis** | **Locked:** 3 × 2U Mini-ITX/mATX rackmount, **17.7" deep** (B0CC2ZMC7M). Not 15.7". Mini-ITX preferred. Handles optional (door gap ~2–3"). **3 × 2U rails.** No front-and-back pair on one 24" shelf. |
| **N hosts × OSDs per host** | **Locked shape:** 3 hosts × 1 HDD day one; +1–2 HDDs per chassis later. Board ≥3 SATA. 4th OSD host optional (host-loss recovery). |
| **10 vs 20 GbE** | OSD writes will be **HDD-bound** after 10G. 20G is compute east-west (Plex transcode, ARC DinD), not OSD. One PCIe NIC: **10G = SFP+ DAC or LC fiber, or RJ45 Cat6a (10GBASE-T)**. There is no IEEE 20GbE PHY; “20G” here is **2×10G** (dual-port SFP+ / two DACs, or LACP) or people meaning **25G (SFP28)**. |
| **mons/mgrs** | Can sit on the 3 storage nodes (usual homelab) or on compute. Not a purchase driver if storage nodes exist. |
| **Control-plane SKU** | **Locked shape:** dedicated mini PC, **~8 CPU / 16 GiB**, NVMe/SSD. Same form as `10`, half the silicon. Exact board still open. **Partition the whole NVMe** for OS + **etcd** — do not leave ~850 GiB dormant like `10`. |
| **Two new worker mini PCs** | Match **`wise-k8s-10` class** (16 CPU / 32 GiB), not the CP SKU. 10/20 GbE with live. |

**How logical need becomes disks (replica 3, 3 OSD hosts):**

RBD is thin: a 9 TiB PVC only occupies disks for **bytes written**, not the quota. Disk buy follows **written data**, not PVC size.

```
usable (filesystem)     = Plex used × 2          = 3.08 TiB × 2 = 6.16 TiB
raw copies              = usable × replica       = 6.16 × 3    = 18.5 TiB
OSD capacity to buy     = raw / fill_ratio
```

Do not plan to fill OSDs to 100%. Ceph `nearfull` defaults to **0.85**. BlueStore metadata is small next to this.

| Step | TiB |
|------|-----|
| Plex used today | 3.08 |
| Usable target (used + 100%) | **6.16** |
| × replica 3 | **18.5** raw if disks were 100% full |
| ÷ 0.85 nearfull | **~22** OSD capacity |
| Per host (3 storage nodes) | **~7.3** |

Drive labels are decimal TB: an “8 TB” disk is **~7.28 TiB**. So **one 8 TB OSD per storage node** is the minimum that matches used+100% at replica 3 with ~85% fill. Two 8 TB per node (today’s 2-disk shape) is ~44 TiB OSD capacity — 2× that minimum.

Other PVCs after +100% are ~0.2 TiB usable (~0.7 TiB raw). Ignore them for the buy; they fit in the same 0.85 slack.

With **exactly 3 hosts** and replica 3, a dead storage node stays degraded (2 copies) until you replace it — leftover free space on the other two cannot hold a third copy. Extra disks are for growth and rebuild *within* a host (OSD disk death), not for host loss.

**Worked raw sizes (replica 3, 100% headroom on logical need, no 0.85 yet):**

| Need definition | Logical target (need × 2) | Raw at replica 3 | OSD buy at 0.85 fill |
|-----------------|---------------------------|------------------|----------------------|
| Plex used 3.08 TiB (+ rest ≈ 3.1) | **6.16 TiB** | ~18.5 TiB | **~22 TiB** (~7.3 TiB/host) |
| Provisioned PVCs (~9.2 TiB) | 18.4 TiB | ~55 TiB | ~65 TiB |
| Fill the 9 TiB Plex PVC only | 18 TiB | ~54 TiB | ~64 TiB |

Today’s **6 × 4.55 TiB = 27 TiB** raw vs **~22 TiB** OSD buy at 0.85: they **meet used + 100% with modest overage** (~5 TiB / ~23%). At 6.16 TiB written they would sit ~69% raw (18.5/27), still under 0.85. They do **not** cover filling the 9 TiB Plex quota at replica 3 (~64 TiB OSD). Preview can keep these six USB 5 TB disks as “some amount of Rook.”

**If new storage is in the live hardware purchase (locked path):** do not move the USB disks onto live. Buy **3 × 2U chassis + SATA HDDs in those boxes**; USB 6×5 TB stays on `11`–`13` as preview Rook. Data **migrates** (RBD copy / rebuild).

**Day-one floor:** 3 hosts × one ~8 TB HDD (~22 TiB OSD at 0.85) = used+100%. **Later:** add HDDs in the empty 2U bays, same count per host.

OSD hosts stay **low CPU/RAM** (HDD, not NVMe). Mini-ITX N100-class + **≥3 SATA** + one **10G NIC** in the PCIe slot.

**OSD host form:** live data nodes are **2U rack chassis with internal 3.5" bays**. Stick/NUC mini PCs, external DAS, and shelf-of-loose-drives are **not** the live OSD form (still fine as rejected alternatives below).

Other shapes considered:

| Form | How 3 HDDs attach | 10GbE | Fit for storage nodes |
|------|-------------------|-------|------------------------|
| Consumer mini PC (Beelink/GMKtec/NUC, ~0.6L) | Does not | Sometimes 2.5G only | **Rejected** |
| **1L workstation mini with PCIe** (e.g. Minisforum MS-01 class) | HBA → external DAS | Onboard 10G, slot for HBA | **Not chosen** — i9-class CPU, HBA heat, extra DAS |
| **Used SFF** (Dell OptiPlex / Lenovo ThinkCentre SFF, not Tiny) | Onboard SATA or HBA | 10G vs HBA slot fight | **Not chosen** |
| **Mini-ITX shoebox** (~5–7 L, no drive bays) | SATA to a nearby cage | NIC in PCIe | **Not chosen** — 2U rack chassis puts the bays in the node |
| **2U Mini-ITX/mATX rack chassis** ([RackChoice B0CC2ZMC7M](https://www.amazon.com/RackChoice-MicroATX-Mini-ITX-Rackmount-Chassis/dp/B0CC2ZMC7M) class) | **HDDs in the node.** Mini-ITX: up to 9×3.5"; mATX: 7×3.5". ATX PSU feeds 12V. 4×80mm intake. | One PCIe typical: **10G NIC or HBA, not both.** Use **board SATA** (4–6 ports) for 1–3 OSDs; 9 bays ≠ 9 controllers. | **Locked** for the 3 live data nodes: **17.7" depth** (B0CC2ZMC7M), not 15.7". 2U × 3 = **6U**. ~20" behind the rails → ~2.3" for rear PSU/NIC cables. Handles in the **2–3" door gap**. Cannot put two 2U units on both ends of a 24" shelf. N100-class Mini-ITX. **3 × 2U sliding rails.** |

Day-one is 1 HDD per node; the host still wants **≥3 SATA/HBA lanes** so disks 2–3 can be added later.

**You do not need a multi-bay DAS.** That box only exists if the OSD host has **no 3.5" bay and no 12V spin-up**. Requirement is hold + 12V + airflow for the HDD, with a **SATA data cable to that host**. Ways to do it:

| How | Day-one (1 disk/host) | Disks 2–3 later |
|-----|----------------------|-----------------|
| OSD chassis **has a 3.5" bay** (SFF, Mini-ITX, 1-bay NAS) | Disk in the node. **No enclosure.** | Second bay in chassis, or add a cage then |
| **Rack shelf as the tray** (Sysracks included shelves) | 3.5" HDD(s) sit on the shelf; SATA data to that host; **12V + some airflow** still required (small PSU/bricks, cabinet fan). Drive **flat** is ~1.0" thick (**under 1U**); ~2U is shelf + clearance, not the disk. On its **side** the 4" width is ~2.3U. | More drives on the same shelf. Gets messy; no hot-swap. |
| **One deep shelf, front/back** (20" usable) | 3 HDDs flat at one end (~12" wide × ~6" deep, **1U**). 3 mini PCs flat at the other end if each is **≤1.75" tall** and **not bottom-intake onto a solid shelf** (feet/vented shelf). Short SATA runs. **1U only if compute is actually 1U-thin**; most mini PCs are ~40–55 mm and need **2U** or a vented gap. | Same shelf; still one 12V domain per host’s disk(s). |
| **1-bay** SATA dock / caddy per node | Small shelf/floor brick, own 12V | Outgrown; replace with a cage or a bigger chassis |
| **4/6-bay cage** per node | Works, mostly empty, rack-hungry | Spare bays are the Rook expansion story |

A cage is optional **expansion furniture**, not a Ceph requirement. One cage per host still applies **if** you use multi-bay boxes (PSU/fan = that node’s disks only). A **shared ATX on one shelf feeding all three nodes’ HDDs** is the same coupling — don’t. One 12V brick (or one PSU) per OSD host’s disk(s).

**Rack fit (planned Sysracks SRW 18.600, [B082YJVBTV](https://www.amazon.com/dp/B082YJVBTV)):** 18U, 19" rails, **24" overall / 20" usable depth**, 24"W × 37"H, two shelves, **~17.75" (451 mm) clear** between rails, 133 lb wall rating. Desktop DAS is **not** 19" rail gear — shelf or cabinet floor. Keep cage fans exhausting into the cabinet’s vents. A 1U/2U **rackmount** JBOD would use rails and skip this math.

| Layout | Fit | U / space | Ceph mapping |
|--------|-----|-----------|--------------|
| 4-bay DAS on its side | ~6.3–6.6" tall | **4U** each | One cage per OSD host (3 cages) |
| Two 4-bay side-by-side on one shelf | Two ~6.6" widths fit; a third does not | **8U** for two cages + **4U** for the third = **12U** if stacked, **8U** if 2+1 | Still 3 hosts ↔ 3 cages |
| **Two 6-bay standing side-by-side** | Typical 6-bay ~5.1" W × ~8.9" H (e.g. TerraMaster D6 class 130×226×218 mm). Two widths ~10" **do** fit 17.75". On their **side** (~8.9" W each) two-across is **too tight** (~17.8"). | **~5U** for that one shelf (8.9" / 1.75") | **12 bays, 3 OSD hosts** — does not divide. Splitting one cage’s SATA across two mini PCs couples those hosts to **one PSU/fan**. Don’t. |
| **Cabinet floor:** 2 cages + 2 ISP modems + UPS | Internal footprint ~21×20". Two standing 6-bays (~5"×9" each) plus a tower UPS and two ONTs **can physically sit**, with ugly cable/heat packing | **0U of rails** (frees shelves) | Same 2-cage vs 3-host problem. UPS+disks+modems at the bottom; the kit fan is on **top**. Wall rating **133 lb** is easy to blow if this is wall-mounted — casters/floor-standing is the realistic mode. |

**Locked for cages:** one enclosure **electrically owned by one OSD host** (PSU/fan failure = that host’s disks only). Two 6-bays are a **space** win, not a 3-node win, unless you drop to **two** OSD hosts (conflicts with replica 3 / 3 hosts) or buy a **third** cage.

## Target for live cluster
1. Capacity needs plus 100%
2. Do not overprovision RAM and CPU for dedicated nodes for Rook/Ceph storage
   a. isolate Rook/Ceph workloads to "storage nodes" and prevent other workloads
   b. **Locked form:** 3 × 2U Mini-ITX/mATX rack chassis, **17.7" deep** (RackChoice B0CC2ZMC7M), as dedicated live data/OSD nodes. Not 15.7" — cannot stack two 2U units on both ends of the 24" Sysracks shelf. SATA HDD in the chassis (USB 5 TB stays on preview). SSD/NVMe bulk **rejected**. Day-one 1× ~8 TB OSD per host; empty bays for +1–2 HDDs later. Board ≥3 SATA; 10G in the one PCIe slot.
   c. **Locked compute:** **1 dedicated CP** (mini PC like `wise-k8s-10` at **½ CPU / ½ RAM**: ~8 CPU / 16 GiB / NVMe) + **3 workers** = **reuse `wise-k8s-10` + 2 new i9/32 GiB mini PCs**. Workers are full-spec, not the CP SKU. `11`–`13` + USB OSDs become preview. **New CP NVMe:** partition/use the **full** device for OS + etcd (dedicated etcd partition). Do not repeat `10`’s 100 GiB LV on a 1 TB drive.
3. A different router than TPLink AX3000 WiFi which supports the live cluster's needs related to routing configuration that prevents behavior like "hairpin NAT"
   a. I'm also open to flashing the router with a custom ROM like DD-WRT if that is a good option

## Target for test cluster
1. Needed capacity to run minimum application footprint for a long horizon project
   a. Using acruet as a model, app pods, keycloak, CNPG instance, OIDC provider, home index
   b. Some amount of Rook storage
