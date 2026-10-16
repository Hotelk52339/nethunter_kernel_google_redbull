# TEST-RESULTS — qcacld-3.0 monitor injection (bramble / WCN3998)

Module under test: `wlan-inject-v12.ko` = **`wlan-inject-FINAL.ko`**
(md5 `e2c53688de505d4f4da0ee5e210bf81a`, matches both deployed copies on the
phone). vermagic `4.19.325-cip136-st20-g2af5306961ae`.
Test APs (2.4 GHz ch 1): `AP-A` <BSSID-A> (-71 dBm), `AP-B`
<BSSID-A2> (-71 dBm), `<neighbour AP>-2923` <BSSID> (-91 dBm).
Tools: Kali chroot aircrack suite (`aireplay-ng -9`, `airodump-ng`).
Baseline module for before/after: pre-RAW build (= previous `wlan-inject-FINAL.ko`,
md5 `6a013ca8…`, preserved as `wlan-inject-PRE-RAW-backup.ko` and on-device at
`/data/local/tmp/wlan-inject-FINAL-backup.ko`).

## Task 1 — Injection success rate (RAW encap)

| Test | Result | Numbers |
|------|--------|---------|
| Baseline 3x `aireplay-ng -9` (old module, no RAW encap) | DONE | 0% / 0/30 = 0% / 6/30 = 20%; historical best 1/11 = 9% |
| RAW encap applied at hidden-vdev creation | PASS | dmesg: `injection tx vdev ready, vdev_id=1` + `TX encap type 0 set on vdev 1, status=0` |
| After (RAW `inj_encap_type=0`, channel-aligned), 3x `-9` | **PASS** | AP-A **30/30 = 100%**, AP-B **30/30 = 100%**, ping RTT 4.0/14.4/24.4 ms |
| In-build A/B: ETHERNET (`inj_encap_type=2`), same boot/channel | PASS (no diff) | AP-A **30/30 = 100%**, AP-B **30/30 = 100%** |
| A/B conclusion | INFO | 9% -> 100% is driven by **channel alignment**; RAW vs Ethernet identical at the 100% ceiling. RAW kept as default (documented firmware knob, zero regressions) |
| Runtime encap switch without reload | PASS | `echo N > /sys/module/wlan/parameters/inj_encap_type` re-applies on next frame batch (used for A/B) |
| Weak AP (-91 dBm) | RF-LIMITED | 0-5/30 (phone TX power asymmetry, not an injection defect) |

## Task 2 — Stress / stability

| Test | Result | Numbers |
|------|--------|---------|
| 10 consecutive `aireplay-ng -9` runs | **PASS** | 10/10 completed, 0 panics, 0 TX errors; AP-A+AP-B **30/30 = 100% in every run**; TX 1716 -> 5226 (3510 frames) |
| Deauth flood (100+ frames required) | **PASS** | **25,600 frames** injected per flood (TX +25600 in ~100 s), run on v11 and again on v12 |
| Flood dmesg danger grep | **PASS** | empty: no `scheduling while atomic`, `BUG:`, `Mgmt desc empty`, `Oops`, `cnss_recovery`, `mhi_process_sfr` |
| Descriptor-pool leak check | **PASS** | ~57k total injected frames on one hidden vdev across the session; no `Mgmt desc empty for id 0`, no TX stall |
| 30-min soak: 6 x `-9` @ 5 min apart, monitor up | **PASS** | 6/6 cycles OK, no danger lines in any cycle, cycle 6 still **30/30 = 100%**; TX delta 2058, RX delta 115,216; no leaks/stalls |

## Task 3 — Regression

| Test | Result | Numbers |
|------|--------|---------|
| Monitor RX (airodump 8-15 s) | **PASS** | 27-30 APs per capture |
| STA round-trip: `echo 0 > con_mode` + `svc wifi enable` | **PASS** (after v12 fix) | WiFi client **connected** to AP-A 5 GHz (866 Mbps VHT, DHCP 192.0.2.10, internet VALIDATED); `dumpsys wifi`: `L3ConnectedState` |
| Crash-path `con_mode 4->0` with hidden vdev present | **PASS** (after v12 fix) | rc=0, continuous uptime, no panic (2 full cycles + 1 extra switch = 3 clean transitions) |
| Monitor re-entry `0->4` (twice) | **PASS** | fresh hidden vdev created each time (cache invalidation works), injection back to **30/30 = 100%** |
| Module reload cycle (reboot -> load -> monitor -> inject) | **PASS** | reboot; auto-load does NOT trigger (documented); `insmod /vendor/lib/modules/wlan.ko` then monitor + inject **100%** (3/3 runs 30/30), STA + monitor again all clean |
| Bluetooth stack up | **PASS** | `bluetooth_on=1`, `state: ON`, `Bluetooth crashed 0 times`; dmesg BT lines only routine servicemanager lookups |
| Module md5 sync (host <-> device) | **PASS** | `wlan-inject-FINAL.ko` = `/vendor/lib/modules/wlan.ko` = `/data/adb/modules/.../wlan.ko` = `e2c53688…` |

### Crash found during regression and fixed (v12)

First STA round-trip on v11 **panicked** the phone
(`bootreason=kernel_panic`, `KP: scheduler_threa
PC:wma_mlme_vdev_notify_down_complete+0x198/0x3b8 [wlan]`). Root cause: the
vdev-MLME DOWN_COMPLETE event can carry NULL data (`wma_mon_mlme_vdev_down_send()`
explicitly sends `(0, NULL)`, and the INIT-state handler forwards event data
as-is) while `wma_mlme_vdev_notify_down_complete()` dereferenced
`((struct wma_target_req *)data)->msg_type` unconditionally. The hidden
`wlan_inj%d` vdev (never started, SM in INIT) hits this at teardown during a
driver mode change. Fix in v12: NULL guard in that handler + injection-vdev
cache invalidation in `__hdd_driver_mode_change()`. Full analysis in
`injection-port-CHANGES.md` §10.6. Verified: 3 clean `4<->0` transitions,
2 fresh boots, zero panics since.

## Operational findings (must-read)

1. **Channel alignment dominates the injection success rate.** `aireplay-ng -9`
   only probes APs heard on the monitor radio's current channel. Pin the channel
   first with `airodump-ng -c <N> wlan0` (a few seconds, also revives RX), then
   target APs on that channel. Same-channel strong APs answer 30/30 = 100%;
   APs at ~-90 dBm stay near 0% (phone TX power limit).
2. **Monitor RX dies after `ip link set wlan0 down` + `up`.** Revive by running
   `airodump-ng` (its channel-set path reprograms the monitor vdev).
   `iw dev wlan0 set channel` fails with EBUSY on this driver.
3. **wlan.ko does not auto-load after reboot** on this setup. Reliable load
   sequence: `svc wifi enable`, wait ~25 s, then `insmod /vendor/lib/modules/wlan.ko`
   if `/sys/module/wlan` is absent.
4. `aireplay-ng -9` immediately after re-entering monitor mode may see 0 APs and
   send a single probe; run the airodump channel pass first and it behaves
   normally (100%).

## Usage sequence (user-facing)

Enable monitor + inject:
```
su
svc wifi enable                    # then wait ~25s; if /sys/module/wlan still absent:
insmod /vendor/lib/modules/wlan.ko
ip link set wlan0 down
echo 4 > /sys/module/wlan/parameters/con_mode
ip link set wlan0 up
# pin the channel to the target APs' channel + revive RX (mandatory preamble):
chroot /data/local/nhsystem/kali-arm64 /usr/sbin/airodump-ng -c <CH> wlan0   # Ctrl-C after a few seconds
chroot /data/local/nhsystem/kali-arm64 /usr/sbin/aireplay-ng -9 wlan0        # or any injection tool
```
Return to STA:
```
ip link set wlan0 down
echo 0 > /sys/module/wlan/parameters/con_mode
svc wifi enable
```
Optional TX encap knob (default 0 = RAW):
`echo 0|1|2|-1 > /sys/module/wlan/parameters/inj_encap_type`
(0=RAW, 1=Native WiFi, 2=Ethernet, -1=firmware default; applied on next frame).
