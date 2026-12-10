# WiFi Frame Injection (monitor-mode TX) — qcacld-3.0 port for bramble

Device: Pixel 4a 5G (`bramble`, SM7250, WCN3998), kernel 4.19 (`4.19.325-cip136-st20`).
Driver: `drivers/staging/qcacld-3.0` (plus `qca-wifi-host-cmn`).
Result: `wlan.ko` builds cleanly (compile rc=0, link rc=0) and is exported to
`bramble-nethunter/wlan-inject-FINAL.ko` (stripped, 16.5 MB, ELF aarch64 relocatable).

This is a **build-only** change. No phone was touched; on-device behavior is untested
and the testing steps below are for whoever flashes the module.

---

## 1. Root cause (confirmed, not re-litigated)

Stock qcacld-3.0 registers the monitor netdev with `wlan_mon_drv_ops`, which contains
only `ndo_open`, `ndo_stop`, `ndo_get_stats` — **no `.ndo_start_xmit`**. The kernel
calls `ops->ndo_start_xmit()` unconditionally (netdevice.h: "Required; cannot be NULL").
The previous carrier-on work (`netif_carrier_on` + `netif_tx_wake_all_queues` in
`__hdd_mon_open`) therefore made the first transmitted skb a NULL function-pointer call
→ oops → `panic_on_oops` → reboot. This is why every carrier_on variant panicked.

**Mandatory fix #1:** install a non-NULL `.ndo_start_xmit` on `wlan_mon_drv_ops`
*before* carrier/TX queues are raised. That is the core of this port.

A second, firmware layer blocks injection even once the host path is fixed: firmware
silently drops management-frame TX from a MONITOR-type vdev (it only accepts AP/STA/
IBSS/OCB). The proven bypass is a **hidden STA-type vdev** used to tag injected frames.
The raw-WMI way of creating that vdev (Loukious `wma_injection_ensure_tx_vdev`) is
documented to crash WCN3990-class firmware, so this port uses the **ex18a driver-API
route** (`hdd_open_adapter()` + `hdd_start_adapter()`), which is verified safe on
WCN3990 and is the correct choice for WCN3998.

---

## 2. Architecture used

Reference: `ex18a/qcacld-monitor-injection` → `patches/injection-working.patch`
(verified on Mi Mix 3 / SDM845 / WCN3990 with an AR9271 capturing injected frames),
plus Loukious hardening for `__hdd_mon_open`.

Data path for one injected frame:

1. Userspace (`aireplay-ng`, `hcxdumptool`, AF_PACKET/SOCK_RAW) sends a radiotap+802.11
   frame to the monitor netdev (`wlan0` in `con_mode=4`).
2. `wlan_mon_drv_ops.ndo_start_xmit` = **`hdd_mon_hard_start_xmit()`** (new) strips the
   radiotap header using `it_len`, leaving the raw 802.11 frame.
3. **`hdd_inject_get_tx_vdev_id()`** (new, lazily on first frame) creates a hidden,
   never-brought-up STA adapter `wlan_inj%d` via `hdd_open_adapter()` +
   `hdd_start_adapter()` and returns its `vdev_id`. This is a real, firmware-recognized
   STA vdev — the firmware accepts mgmt TX from it (unlike MONITOR).
4. **`wma_inject_frame_via_vdev()`** (new) submits the frame through the driver's own
   **`wlan_mgmt_txrx_mgmt_frame_tx()`** path. This allocates a real mgmt-TX descriptor,
   so the firmware completion frees the nbuf (avoids the DMA-nbuf leak / descriptor-pool
   exhaustion that stalls all mgmt TX after a few thousand frames — the "Mgmt desc empty
   for id 0" bug).
5. `__hdd_mon_open` raises carrier + wakes TX queues via
   `wlan_hdd_netif_queue_control(WLAN_START_ALL_NETIF_QUEUE_N_CARRIER)` (safe now that
   `ndo_start_xmit` exists), so userspace no longer gets ENETDOWN.

Deliberately **not** used: Loukious's raw-WMI hidden-vdev sequence
(`wma_injection_ensure_tx_vdev`, msleep 150/150/100) — it crashes WCN3990-class firmware
and must not be used on WCN3998. The giant Loukious `wlan_hdd_frame_inject.c` framework
was unhooked from the build for the same reason (its TX path routes into raw WMI).

---

## 3. Files changed (what / why)

### `core/wma/inc/wma_frame_inject.h` — replaced (ex18a)
Declares `wma_inject_frame_via_vdev(void *wma_handle, uint8_t tx_vdev_id, uint8_t *frame,
uint32_t frame_len)`. Replaces the Loukious header (which exposed the raw-WMI API).
Deliberately does not include `wma.h` to avoid `IEEE80211_CHAN_*` macro collisions.

### `core/wma/src/wma_frame_inject.c` — replaced (ex18a)
Implements `wma_inject_frame_via_vdev()`. Gets the objmgr vdev + self-peer, allocates an
nbuf, copies the frame, and calls `wlan_mgmt_txrx_mgmt_frame_tx(self_peer, NULL, wmi_buf,
NULL, NULL, WLAN_UMAC_COMP_MGMT_TXRX, &mgmt_param)`. On error it frees the nbuf (the
completion path owns it on success). Replaces the Loukious 2100-line raw-WMI file.

### `core/hdd/src/wlan_hdd_main.c` — modified
- Includes: `wlan_hdd_frame_inject.h` → `wma_frame_inject.h` + `qdf_util.h` (for
  `qdf_le16_to_cpu`).
- `__hdd_mon_open()`:
  - Added an idempotency guard at the top (Android daemons re-issue ifup): if already
    opened in monitor mode, just force carrier/queues up and return.
  - Replaced the previous direct `netif_carrier_on`/`netif_tx_wake_all_queues` block with
    `wlan_hdd_netif_queue_control(adapter, WLAN_START_ALL_NETIF_QUEUE_N_CARRIER,
    WLAN_CONTROL_PATH)` (Loukious semantics; also resets `pause_map`). This is now safe
    because `ndo_start_xmit` exists.
- Added (all under `#ifdef FEATURE_MONITOR_MODE_SUPPORT`):
  - `struct hdd_minimal_radiotap_header` (local layout; avoids `ieee80211_radiotap.h`
    macro collision).
  - `g_hdd_inject_tx_vdev_id` cache + **`hdd_inject_get_tx_vdev_id()`** (hidden STA vdev).
  - **`hdd_mon_hard_start_xmit()`** (radiotap strip + inject).
  - `wlan_mon_drv_ops` now sets **`.ndo_start_xmit = hdd_mon_hard_start_xmit`** — the
    panic fix.
- `hdd_start_all_adapters()`: added an SSR-revive block that restarts the hidden
  `wlan_inj` adapter via `hdd_start_adapter()` and refreshes `g_hdd_inject_tx_vdev_id`,
  because the hidden adapter is never netif-up and would otherwise be skipped after a
  subsystem restart (injection would silently die until reboot).

### `core/hdd/src/wlan_hdd_tx_rx.c` — modified
- Removed `#include "wlan_hdd_frame_inject.h"` and the dead `__hdd_hard_start_xmit`
  monitor redirect (it called `hdd_frame_inject_send_skb` and lived on `wlan_drv_ops`,
  which monitor mode does not use — so it never ran and referenced the removed framework).
- Added a comment explaining monitor injection is handled in `wlan_hdd_main.c`.

### `Kbuild` — modified
- Removed the four Loukious HDD framework objects from the build:
  `wlan_hdd_frame_inject.o`, `wlan_hdd_inject_security.o`, `wlan_hdd_frame_validate.o`,
  `wlan_hdd_frame_inject_debug.o` (their TX path routes into raw WMI — unsafe on WCN3998).
- Kept `WMA_OBJS += $(WMA_SRC_DIR)/wma_frame_inject.o` (now the ex18a implementation).
- Kept `CONFIG_FEATURE_FRAME_INJECTION_SUPPORT := y` + `cppflags` and the extra `-I` (left
  in place to avoid disturbing the existing config; harmless).

> The Loukious framework source files remain on disk (untracked) but are **not compiled**.

---

## 4. API incompatibilities fixed for bramble 4.19

1. **`adapter->session_id` → `adapter->vdev_id`**: ex18a's tree uses `session_id`; the
   bramble `struct hdd_adapter` field is `vdev_id` (verified: `wlan_hdd_main.h:1190`).
   Fixed in both `hdd_inject_get_tx_vdev_id()` and the SSR-revive block.
2. **Handle-based CDP / mgmt TX**: used `wlan_mgmt_txrx_mgmt_frame_tx()` (the 4.19 entry
   point registered as UMAC `mgmt_tx_send`), which internally picks `wmi_mgmt_unified_cmd_send`
   or `cdp_mgmt_send_ext` — no raw CDP signature drift to fight.
3. **`qdf_le16_to_cpu`**: available in `qdf_util.h` (explicitly included) for the radiotap
   `it_len` conversion.
4. **`wma_utils.c` del_bss_resp teardown fix (Loukious) — OMITTED (deliberate).**
   The fix passes a `struct del_bss_resp` in the monitor `WLAN_VDEV_SM_EV_DOWN_COMPLETE`
   event instead of NULL. `struct del_bss_resp` is **not defined anywhere in the bramble
   tree** (verified tree-wide), and no `DOWN_COMPLETE` consumer casts the event data to it
   (`vdev_mlme_sm.c` forwards it opaquely / handles NULL). Porting it would require
   inventing a struct the consumer never reads — a net risk with no benefit on this tree
   generation. The stock `(..., 0, NULL)` behavior is kept. **This is the one piece of the
   planned Loukious hardening intentionally left out**; if a future bramble tree defines
   `struct del_bss_resp` and its DOWN_COMPLETE consumer requires it, revisit.

All other planned pieces (ndo_start_xmit, hidden vdev, mgmt_frame_tx descriptor path,
carrier raise, idempotency, SSR revive) are in.

---

## 5. Build & verification (done)

- Clean build of `out-s2/drivers/staging/qcacld-3.0` + `qca-wifi-host-cmn`:
  **compile rc=0, modules/link rc=0**.
- Artifact: `out-s2/drivers/staging/qcacld-3.0/wlan.ko`.
- `nm` confirms injection symbols:
  - `wma_inject_frame_via_vdev` (global `T`)
  - `hdd_mon_hard_start_xmit` (local `t`; `hdd_inject_get_tx_vdev_id` is inlined into it —
    its log strings are present in the binary)
- `strings` confirms wiring (`wma_inject: injection tx vdev ready`, `revived injection
  vdev after SSR`, `wma_inject: tx vdev ... not active`) and confirms **no** leftover
  references to the removed framework (`hdd_frame_inject_send_skb`, `wma_send_injection_
  frame_to_fw`, `wma_injection_ensure_tx_vdev`).
- `modinfo` vermagic: `4.19.325-cip136-st20-g2af5306961ae SMP preempt mod_unload
  modversions aarch64`.
- Exported stripped module: **`bramble-nethunter/wlan-inject-FINAL.ko`** (16.5 MB,
  ELF 64-bit aarch64 relocatable, has `init_module`/`cleanup_module`).

---

## 6. How to test on device (NOT done here)

> Warning: firmware asserts on these SoCs escalate to a full kernel panic via the cnss2
> recovery handler. Capture logs before/during the test (see §7 of
> `research_notes/.../carrier_panic_root_cause.md`: pstore/ramoops + `adb shell dmesg -w`).

1. Flash/load the module (see rollback path below for the expected install location).
   Reboot so `wlan.ko` is the new one.
2. Enter monitor mode:
   ```
   ip link set wlan0 down
   echo 4 > /sys/module/wlan/parameters/con_mode
   ip link set wlan0 up
   ```
   Expect: no panic; `dmesg` shows the monitor open / carrier-up path. `ip link show wlan0`
   should show `UP` with carrier (not `NO-CARRIER`).
3. First injected frame lazily creates the hidden vdev — `dmesg` should show
   `wma_inject: injection tx vdev ready, vdev_id=N`.
4. Injection test (from a second radio capturing, ideally):
   ```
   aireplay-ng --test wlan0          # or: aireplay-ng -9 wlan0
   aireplay-ng -0 5 -a <AP_MAC> wlan0   # deauth test
   ```
   A second receiver (AR9271/ath9k in monitor mode) should capture the injected frames.
5. Watch `dmesg` for `wma_inject: ...` lines and for firmware asserts
   (`mhi_process_sfr`, `cnss_recovery_handler`). If injection works but some frame types
   (deauth/disassoc) don't radiate, that is a known firmware per-frame-type limit on newer
   chips — probe/assoc frames are the reliable first test.
6. Leave monitor mode: `echo 0 > /sys/module/wlan/parameters/con_mode` (after `ip link set
   wlan0 down`).

---

## 7. Rollback

- The deployed module lives at:
  `/data/adb/modules/nh_internal_bt/system/vendor/lib/modules/wlan.ko` (NetHunter/Magisk
  module overlay). To roll back, restore the previous `wlan.ko` there and reboot.
- A previous known-good module is also on the host at `bramble-nethunter/` (e.g.
  `wlan-inject-v*.ko`, `wlan-inject-stripped.ko`) if a pre-injection build is needed.
- Kernel-tree backups of the edited/untracked files are in WSL at
  `/root/bramble/backup-inject/` (`*.preport` = tracked files before this port;
  `*.loukious` = the replaced framework headers/sources).

---

## 8. Status / what remains

**Done:** ex18a injection architecture ported; mandatory `ndo_start_xmit` panic fix in
place; hidden STA vdev via driver API (not raw WMI); descriptor-based mgmt TX; carrier +
idempotent monitor open; SSR revive; API drift fixed; `wlan.ko` builds and links clean;
injection symbols verified; stripped module exported.

**Untested / remaining (on-device):**
- Actual over-the-air injection on WCN3998 firmware — must be validated with a second
  radio. FullMAC firmware may still drop some frame types; the hidden-STA-vdev trick is
  the documented bypass but is not proven on this exact firmware until tested.
- `wma_vdev_param` **RAW encap** (`tx_encap_type = RAW`) on the hidden vdev was *not* set;
  ex18a's verified path did not require it, but if frames reach `ndo_start_xmit` yet do
  not radiate, setting RAW encap on the hidden vdev is the next documented knob to try.
- The `del_bss_resp` monitor-teardown fix is intentionally omitted (§4.4) — revisit only
  if a tree defines that struct and its consumer requires it.

**No blockers** for producing a working `wlan.ko`; the only known open risk is
firmware-side on-air behavior, which is inherently a device-test question.

---

## 9. On-device root cause + fix (post-build testing)

The build-only port above was deployed and tested on the phone. Two real bugs
were found and fixed. This section supersedes the "Untested" items in §8.

### 9.1 Bug #1 — kernel panic on first TX: sleeping code in `ndo_start_xmit`

**Symptom (pstore, PID 6439, `aireplay-ng -9`):**
```
device wlan0 entered promiscuous mode
BUG: scheduling while atomic: aireplay-ng/6439/0x00000203
   dev_hard_start_xmit+0xd0/0x35c
   __dev_queue_xmit+0x9f0/0xdd4
...
WARNING: CPU: 7 PID: 6439 at kernel/softirq.c:160 local_bh_enable+0x8c/0xa4
   lr : fpsimd_restore_current_state+0x48/0xc4
Unable to handle kernel paging request at virtual address 000000649ae39000
   pc : 000000649adf6754          <- CPU jumped to a USERSPACE address
Kernel panic - not syncing: Fatal exception in interrupt
reset message: KP: aireplay-ng PC:0x649adf6754 LR:0x649adf66f8
```

**Root cause:** `hdd_mon_hard_start_xmit()` is `ndo_start_xmit`, so it runs in
softirq/BH (atomic) context. But it called the injection path **directly**:
```c
tx_vdev_id = hdd_inject_get_tx_vdev_id(hdd_ctx);   /* hdd_open_adapter()+hdd_start_adapter(): mutex/wait */
wma_inject_frame_via_vdev(wma_handle, ...);          /* -> wlan_mgmt_txrx_mgmt_frame_tx(): may sleep */
```
Both can sleep. Calling them from `ndo_start_xmit` produced `BUG: scheduling
while atomic`, which corrupted scheduler/kernel state and escalated to a fatal
exception (the CPU ended up at a userspace address). This is exactly the
"context mismatch" failure mode: ex18a/Loukious defer the sleeping mgmt-TX work
to a work item; the naive port called it inline from softirq.

**Fix:** `hdd_mon_hard_start_xmit()` now only copies the raw 802.11 frame onto a
small queue, schedules `hdd_inject_work`, consumes the skb exactly once
(`kfree_skb`), and returns `NETDEV_TX_OK`. `hdd_inject_work_fn()` runs in
process context (workqueue) and performs `hdd_inject_get_tx_vdev_id()` +
`wma_inject_frame_via_vdev()`. The skb is copied (not DMA'd), so no AF_PACKET
`skb->cb` / QDF-ctxt contamination is carried downstream (no `qdf_nbuf_reset_ctxt`
needed); `wma_inject_frame_via_vdev` allocs a fresh nbuf anyway.

### 9.2 Bug #2 — every injected frame silently dropped (radiotap assumption)

**Symptom (after the panic fix):** phone survived but `tx_packets=0`, `wlan_inj`
never created. Diagnostic log:
```
hdd_mon_hard_start_xmit: wma_inject: mon_xmit len=42
hdd_mon_hard_start_xmit: wma_inject: drop bad rtap_len=0 len=42
```

**Root cause:** the parser unconditionally treated `skb->data` as a radiotap
header and stripped `it_len` bytes. But `aireplay-ng` on this FullMAC monitor
netdev sends the **bare 802.11 frame** (no radiotap), so `it_len` read the 802.11
Duration field (=0) and every frame failed the `rtap_len >= 8` check and was
dropped. (The ex18a reference assumes radiotap; some aircrack builds send bare
802.11 on ARPHRD_IEEE80211_RADIOTAP.)

**Fix:** strip radiotap **only when a well-formed one is present**
(`it_version == 0` and a sane `it_len`); otherwise treat the whole skb as the
bare 802.11 frame. Handles both radiotap-prepend and bare-802.11 senders.

Also, `hdd_mon_hard_start_xmit()` now updates `adapter->stats.tx_packets/tx_bytes`
so the netdev TX counter reflects frames that left `ndo_start_xmit`
(`hdd_get_stats()` returns `&adapter->stats`).

### 9.3 On-device test results (this fix)

Deployed `/data/adb/modules/nh_internal_bt/system/vendor/lib/modules/wlan.ko`
(vermagic `4.19.325-cip136-st20-g2af5306961ae`), rebooted, `svc wifi enable`,
`insmod /vendor/lib/modules/wlan.ko`, then `aireplay-ng -9 wlan0` (NetHunter Kali
chroot; `dev`,`proc`,`sys` bind-mounted):

- **Phone survives** `aireplay-ng -9 wlan0` — no panic across repeated runs.
- `ip -s link show wlan0`: **`TX: packets 50`** (>0), **`RX: packets 401`**.
- RX confirmed: `airodump-ng` saw **25 APs** (AP-A, AP-B, <neighbour AP>, ...).
- Injection confirmed: `aireplay-ng -9` reported `Found 5 APs`, ran directed probe
  requests and got **`1/11: 9%`** — injected probes are radiating and being
  answered by real APs. Hidden `wlan_inj0` (vdev_id=1) auto-created on first frame.

### 9.4 What remains

- **Injection success rate is partial (~9%).** All frames leave `ndo_start_xmit`
  and are submitted via `wlan_mgmt_txrx_mgmt_frame_tx` (no host-side drops), so
  the low rate is firmware/on-air behavior (FullMAC mgmt-TX drops / per-frame-type
  limits), as anticipated in §8. Next documented knob: set **RAW encap**
  (`wma_vdev_param` `tx_encap_type = RAW`) on the hidden `wlan_inj` vdev — not
  attempted here.
- The `del_bss_resp` monitor-teardown fix remains intentionally omitted (§4.4).

---

## 10. RAW encap + stress + regression (this round)

Module: `wlan-inject-v11.ko` (= `wlan-inject-FINAL.ko` after sync), vermagic
`4.19.325-cip136-st20-g2af5306961ae`. All measurements on the phone itself
(2.4 GHz, channel 1, `AP-A` = <BSSID-A> at -71 dBm, `AP-B` =
<BSSID-A2> at -71 dBm, `<neighbour AP>-2923` = <BSSID> at -91 dBm),
using the Kali-chroot aircrack suite (`airodump-ng` / `aireplay-ng -9`).

### 10.1 What changed in the code (all additive; the §9 working path is untouched)

1. **TX encap type on the hidden injection vdev** (`core/wma/src/wma_frame_inject.c`,
   `core/wma/inc/wma_frame_inject.h`, `core/hdd/src/wlan_hdd_main.c`):
   new `wma_inject_set_tx_encap()` sends
   `WMI_VDEV_PARAM_TX_ENCAP_TYPE` (`wmi_vdev_param_tx_encap_type`) for the hidden
   `wlan_inj%d` vdev. Value follows the firmware's `enum wmi_pkt_type`
   (`fw-api/fw/wmi_unified.h:11656`): **`WMI_PKT_TYPE_RAW = 0`**, `NATIVE_WIFI = 1`,
   `ETHERNET = 2`. (Note: some community write-ups say "RAW = 2"; that is wrong for
   this fw-api - the header comment for `WMI_VDEV_PARAM_TX_ENCAP_TYPE` explicitly
   says "enum wmi_pkt_type is to be used", and Loukious commit 25875eb uses
   `htt_cmn_pkt_type_raw`, which is also 0. This tree has no
   `WMI_VDEV_PARAM_RX_ENCAP_TYPE`, so RX encap is not set.)
   It is applied in the code path that creates the vdev
   (`hdd_inject_get_tx_vdev_id()`, right after `hdd_start_adapter()`), re-pushed
   after SSR revive, and re-pushed whenever the module parameter changes.
2. **Runtime-switchable module parameter `inj_encap_type`**
   (`/sys/module/wlan/parameters/inj_encap_type`, 0644):
   `0` = RAW (default), `1` = Native WiFi, `2` = Ethernet, `-1` = never touch the
   firmware default. The value is (re)applied on the next injected frame batch, so
   the encap type can be A/B-tested without rebuilding or reloading.

Verified in dmesg at first injected frame:
```
hdd_inject_get_tx_vdev_id: wma_inject: injection tx vdev ready, vdev_id=1
wma_inject: TX encap type 0 set on vdev 1, status=0
```

### 10.2 Injection success rate: before / after

Baseline measurement (old deployed module, no RAW encap, 3x `aireplay-ng -9`),
same room, same night:

| run | result |
|-----|--------|
| 1 | broadcast probe: "No Answer", Found 0 APs (RX dead at that moment) |
| 2 | Found 1 AP (MTSRouter_C91C, ch 4): **0/30 = 0%** |
| 3 | Found 1 AP (FerrariN, ch 4): **6/30 = 20%** ("Injection is working!") |
| historical (§9.3) | **1/11 = 9%** |

After (v11, **monitor channel aligned to the target APs' channel** first -
see 10.4; `inj_encap_type=0` RAW):

| test | AP-A (ch1, -71) | AP-B (ch1, -71) | <neighbour AP> (ch1, -91) |
|------|-------------------|-------------------|--------------------|
| rawA run 3 | **30/30 = 100%** | **30/30 = 100%** | - |
| ethB run 3 (`inj_encap_type=2`) | **30/30 = 100%** | **30/30 = 100%** | - |
| stress10 (10 runs) | **10/10 runs 30/30 = 100%** | **10/10 runs 30/30 = 100%** | 0-3/30 (RF-limited) |

aireplay also measured **ping RTT over injected probe/response pairs**:
min/avg/max 4.0/14.4/24.4 ms - injected frames round-trip through real APs.

**Attribution.** The dominant factor in the 9% -> 100% jump is **channel
alignment**: `aireplay-ng -9` only probes APs whose beacons arrive on the monitor
radio's *current* channel, and answers only arrive on that channel. With the
radio parked on the APs' channel, every same-channel AP answers 30/30. The one
channel-1 AP that stays at ~0% is -91 dBm (the phone cannot reach it - power
asymmetry), which is an RF limit, not an injection limit. **RAW encap itself
shows no measurable difference at this ceiling**: RAW (0) and Ethernet (2) both
score 30/30 = 100% on the same APs (in-build A/B via `inj_encap_type`, same
boot, same channel). RAW is kept as the default because it is the documented
knob for firmware-side raw-802.11 treatment (Loukious "raw_encap" stage), costs
nothing, and showed zero regressions or panics.

### 10.3 Stress / stability

- **10 consecutive `aireplay-ng -9` runs**: 10/10 completed, **zero panics**,
  0 host-side TX errors, TX counter climbed 1716 -> 5226 (3510 frames).
  Strong APs answered **30/30 = 100% in every run**; weak AP 0-3/30.
- **Deauth flood** (`aireplay-ng -0 100` bursts, `-a` directed + `-a/-c` variants):
  **25,600 frames injected** in 2 bursts (TX 5226 -> 30826) in ~100 s.
  dmesg danger grep (`scheduling while atomic|BUG:|Mgmt desc empty|cnss_recovery|
  mhi_process_sfr|Unable to handle|Oops|WARNING: CPU`) = **empty**. Interface
  alive, no descriptor-pool stall ("Mgmt desc empty" never appeared despite
  ~31k total injected frames on one vdev), no TX stalls.
- **30-minute soak** (6 x `aireplay-ng -9` spaced 5 min, monitor up throughout):
  see 10.5 for the final soak table.

### 10.4 Monitor RX lifecycle - important operational finding

- Monitor RX (airodump seeing beacons) **dies after a `ip link set wlan0 down` +
  `up` cycle** on the monitor interface (RX counter freezes at its last value).
  It is **revived by running `airodump-ng`** (its channel-set/hopping path
  reprograms the monitor vdev channel); afterwards RX counts climb again.
- `iw dev wlan0 set channel <N>` fails with `-16 EBUSY` on this driver
  (`.set_monitor_channel = wlan_hdd_cfg80211_set_mon_ch` rejects it in this
  state). airodump's own channel selection works - so the practical way to pin
  the monitor channel is **`airodump-ng -c <N> wlan0`** for a few seconds.
- Practical rule: after entering monitor mode (or bouncing the iface), run a
  short `airodump-ng -c <target channel>` pass before `aireplay-ng`; run
  injection tests against APs on that same channel.

### 10.5 Regression + final numbers (v12)

- **Stress**: 10x `aireplay-ng -9` = 10/10 runs, strong APs **30/30 = 100% in
  every run**, TX 1716 -> 5226, zero panics. Deauth flood = **25,600 frames**
  per run (done on v11 and again on v12), danger grep empty, no descriptor
  stall after ~57k injected frames total. **30-min soak** (6 cycles, 5 min
  apart): 6/6 clean, cycle 6 still 30/30 = 100%, TX delta 2058, RX delta
  115,216, no leaks/stalls/panics.
- **Monitor RX**: airodump sees 27-30 APs per 8-15 s capture. PASS.
- **STA round-trip** (v12): `echo 0 > con_mode` + `svc wifi enable` -> WiFi
  client connects to AP-A 5 GHz (866 Mbps VHT, DHCP 192.0.2.10, internet
  VALIDATED). PASS (on v11 this panicked - see 10.6).
- **Monitor re-entry x2**: `0 -> 4` twice; a fresh hidden vdev is created each
  time (cache invalidation works) and injection returns to **30/30 = 100%**
  after each re-entry. PASS.
- **Module reload cycle**: reboot -> wlan.ko does NOT auto-load (see below) ->
  `insmod /vendor/lib/modules/wlan.ko` -> monitor + inject **100%** (3/3 runs
  30/30) -> STA -> monitor -> inject 100%. PASS. Reliable load sequence:
  `svc wifi enable`, wait ~25 s, `insmod /vendor/lib/modules/wlan.ko` if
  `/sys/module/wlan` is absent.
- **Bluetooth**: `svc bluetooth enable` -> `state: ON`, `Bluetooth crashed 0
  times`; no BT errors in dmesg. PASS.
- **Artifact sync**: `wlan-inject-FINAL.ko` == `/vendor/lib/modules/wlan.ko` ==
  `/data/adb/modules/nh_internal_bt/system/vendor/lib/modules/wlan.ko`, md5
  `e2c53688de505d4f4da0ee5e210bf81a`. The pre-RAW working build (§9 state) is
  preserved for rollback at `bramble-nethunter/wlan-inject-PRE-RAW-backup.ko`
  (md5 `6a013ca84c60ebcfca82d31050685b41`; also on-device at
  `/data/local/tmp/wlan-inject-FINAL-backup.ko`).
- Final dmesg: only the two known, unrelated boot warnings
  (`jump_label_update`, `kthread_mod_delayed_work`) and one non-fatal
  `release_pages` WARNING from a userspace `madvise()` path (mm/memcontrol,
  not wlan-related). bootreason `reboot` on the final boot.

### 10.6 Mode-switch panic found and fixed (v12)

First attempt at the "return to STA mode" regression (`echo 0 >
/sys/module/wlan/parameters/con_mode` after injecting) **panicked the phone**
(pstore: bootreason `kernel_panic`, `reset message: KP: scheduler_threa
PC:wma_mlme_vdev_notify_down_complete+0x198/0x3b8 [wlan]`).

**Crash** (pstore `dmesg-ramoops-0/1`, previous boot):
```
wlan: __hdd_driver_mode_change: Driver mode changing to 0
wlan: wlan_vdev_mlme_get_cmpt_obj: vdev is NULL
wlan: pe_find_session_by_session_id: Invalid sessionId: 255
Unable to handle kernel NULL pointer dereference at virtual address 0000000000000170
pc : wma_mlme_vdev_notify_down_complete+0x198/0x3b8 [wlan]
lr : vdevmgr_notify_down_complete+0x4c/0x5c [wlan]
Call trace: wma_mlme_vdev_notify_down_complete -> vdevmgr_notify_down_complete
 -> mlme_vdev_state_init_event -> wlan_sm_dispatch
 -> wlan_vdev_mlme_sm_deliver_evt -> wma_handle_vdev_detach
 -> wma_vdev_detach -> wma_mc_process_handler -> scheduler_thread
```

**Root cause.** This is the §4.4 "del_bss_resp / DOWN_COMPLETE event data"
issue in its true form (the §4 analysis concluded the event data was unused -
that was wrong). The vdev-MLME state machine legitimately delivers
`WLAN_VDEV_SM_EV_DOWN_COMPLETE` with **NULL event data**:
`wma_mon_mlme_vdev_down_send()` passes `(0, NULL)`, and the INIT-state handler
forwards event data as-is. `wma_mlme_vdev_notify_down_complete()` (wma_utils.c)
casts the data to `struct wma_target_req *req` and immediately reads
`req->msg_type` **without a NULL check** -> NULL+0x170 deref -> oops -> panic.
The hidden injection vdev (`wlan_inj%d`) is a never-connected STA vdev whose
vdev-MLME SM sits in INIT state, so its deletion during the driver mode change
takes exactly this path. (Pre-existing latent bug in the stock handler, reached
for the first time because injection creates a vdev that is deleted before ever
being started; not introduced by the RAW-encap change - that only sends one
WMI vdev-param.)

**Fix (v12):**
1. `wma_mlme_vdev_notify_down_complete()`: handle `req == NULL` (nothing is
   waiting for a response when the event carries no request) - logs and returns
   success instead of dereferencing.
2. `__hdd_driver_mode_change()`: forget the cached injection vdev id
   (`g_hdd_inject_tx_vdev_id = -1`) at the start of the mode change, so a later
   monitor session lazily creates a fresh injection vdev instead of tagging
   frames with a stale, deleted vdev id.

**Verified on device (v12):** three clean `con_mode 4<->0` transitions across
two boots (including two full monitor->inject->STA->monitor->inject cycles),
`wlan_inj` recreated with a fresh `injection tx vdev ready` log after every
re-entry, STA client connects (AP-A 5 GHz, DHCP, internet validated),
injection 30/30 = 100% before and after every switch, zero panics
(`bootreason=reboot` on subsequent boots).

---

## 11. Monitor mode channel reporting (v13) - removes the `--ignore-negative-one` need

### 11.1 What was wrong

The monitor interface never answered the question "which channel are you on?":

- `aireplay-ng -9 -e AP-A -a <BSSID-B> wlan0` printed
  `Waiting for beacon frame (BSSID: ...) on channel -1`, then
  `Couldn't determine current channel for wlan0, you should either force the
  operation with --ignore-negative-one or apply a kernel patch` and aborted.
- `iw dev wlan0 info` had no `channel` line at all.
- `iwconfig`/SIOCGIWFREQ on `wlan0` failed (no handler).

Root cause is in qcacld-3.0 - both channel *query* paths were unimplemented,
while the SET path worked fine (dmesg already showed
`__wlan_hdd_cfg80211_set_mon_ch: ... channel 13`):

1. **nl80211:** `wlan_hdd_cfg80211_ops` had no `.get_channel` op.
   `nl80211_send_iface()` (net/wireless/nl80211.c, kernel 4.19) only emits
   `NL80211_ATTR_WIPHY_FREQ` when `rdev->ops->get_channel` exists - without
   the op there is simply no channel attribute to send.
2. **wext:** the driver installs its own `we_handler_def` with
   `.num_standard = 0` / `.standard = NULL`. `get_handler()`
   (net/wireless/wext-core.c) prefers `dev->wireless_handlers` over the
   cfg80211 wext fallback, so `SIOCGIWFREQ` had no handler on any driver
   interface. (The tree has no `__iw_get_freq`/`iw_get_freq` at all - the
   wext giwfreq handler simply did not exist in this driver version.)
3. aircrack-ng's `get_channel()` reads SIOCGIWFREQ and/or nl80211; both fail
   -> `-1` -> the `--ignore-negative-one` workaround.

### 11.2 Where the monitor channel actually lives

Both SET paths record it through `hdd_select_cbmode()` ->
`hdd_mon_select_cbmode()`, which writes `sta_ctx->ch_info.channel`
(struct `hdd_mon_set_ch_info` in `wlan_hdd_main.h`):

- `__wlan_hdd_cfg80211_set_mon_ch()` (nl80211 `set_monitor_channel`, i.e.
  `airodump-ng -c 13` / `iw dev wlan0 set channel N`) - `hdd_mon_select_cbmode`
  sets `ch_info->channel = operationChannel`.
- `wlan_hdd_set_mon_chan()` (wext private + resume re-apply) - same, plus
  `adapter->mon_chan = chan`.

A monitor interface has no CSR/connection session, so cfg80211/wext cannot
derive the channel from a connection context - the recorded value is the
single source of truth.

### 11.3 The fix (4 files, ~170 lines, patch `0012-monitor-channel-reporting.patch`)

- `wlan_hdd_get_mon_chan()` (wlan_hdd_main.c/.h): returns the recorded
  channel - primary `sta_ctx->ch_info.channel` (the exact value the SET path
  stores), fallback `adapter->mon_chan`, `-EOPNOTSUPP` for non-monitor
  adapters, `-ENOENT` when no channel was set yet. NULL-checked.
- `wlan_hdd_cfg80211_get_channel()` registered as cfg80211 `.get_channel`
  (wlan_hdd_cfg80211.c): for `NL80211_IFTYPE_MONITOR` fills the chandef
  (20 MHz, `freq = cds_chan_to_freq(chan)`, `ieee80211_get_channel()`),
  other iftypes keep the old `-EOPNOTSUPP` behavior. This feeds both
  `iw dev wlan0 info` and cfg80211's `cfg80211_wext_giwfreq()`.
- `we_iw_get_freq()` (wlan_hdd_wext.c): new standard wext SIOCGIWFREQ
  handler returning `m = <freq MHz>, e = 6, i = <chan>` (exactly what
  iwconfig prints as `Frequency:2.472 GHz  Channel:13`), wired into
  `we_handler_def` at index `IW_IOCTL_IDX(SIOCGIWFREQ)` only - every other
  standard ioctl behaves byte-for-byte as before.

### 11.4 Verification on device (all without `--ignore-negative-one`)

Deployed as `/data/adb/modules/nh_internal_bt/system/vendor/lib/modules/wlan.ko`
(in-place overwrite, SELinux context `vendor_kernel_modules` preserved),
rebooted, `svc wifi enable`, `echo 4 > con_mode`, pinned channel 13 with
`airodump-ng -c 13 wlan0` for ~4 s. Results:

| Test | Result |
|---|---|
| `iw dev wlan0 info` | `channel 13 (2472 MHz), width: 20 MHz, center1: 2472 MHz` (before: no channel line) |
| SIOCGIWFREQ (`m/e/i` = 2472/6/13) | `Frequency:2.472 GHz  Channel:13` - verified with two independent ioctl consumers (a freestanding aarch64 probe on Android and a python ioctl script in the Kali chroot; `iwconfig` itself is not installed in the chroot - wireless-tools is missing - but the query it performs is byte-identical) |
| `aireplay-ng -9 -e AP-A -a <BSSID-B> wlan0` | `Waiting for beacon frame ... on channel 13`, `Injection is working!`, **30/30 = 100%** |
| `aireplay-ng -0 5 -a <BSSID-B> wlan0` | 5x `Sending DeAuth (code 7) to broadcast`, TX packets 123 -> 763 |
| `iw dev wlan0 set channel 6` (nl80211 set_monitor_channel) | works, no timeout; `iw dev wlan0 info` then shows `channel 6 (2437 MHz)` - proves GET reads the value SET stored |
| STA regression (`echo 0 > con_mode`, `svc wifi enable`) | wlan0 back to `type managed`, reconnected to AP-A (5 GHz, -32 dBm, TX/RX flowing), IP intact |
| Monitor re-entry | channel reports again after re-pinning; second `aireplay-ng -9` run: 30/30 = 100% |
| Stability | 0 oops/panic/BUG in dmesg; new handler logs `wlan_hdd_cfg80211_get_channel: monitor channel 13 freq 2472` (and `6 freq 2437` after the channel change) |

### 11.5 Artifacts

- `github-repo/patches/0012-monitor-channel-reporting.patch` - the full diff
  with commit-style header.
- `wlan-inject-FINAL.ko` - rebuilt and in sync with what is deployed
  (stripped, 16 543 824 bytes; deployed copy md5-matches).

Known limits: before any channel is set (fresh monitor mode entry) the
report is absent (`-ENOENT`) exactly as before - the first `airodump-ng -c`
or `iw set channel` records it. STA/SAP interfaces are untouched: nl80211
still returns `-EOPNOTSUPP` for them (unchanged behavior), only the monitor
interface learned to answer.
