# TEST-RESULTS — NetHunter kernel for Pixel 4a 5G (bramble), LineageOS 23.2

All results come from a Google Pixel 4a 5G (`bramble`) on LineageOS 23.2 (nightly
20261010) with Magisk 30.7 and the Kali NetHunter chroot. Test access points belong
to the owner of the device. There were no kernel panics, oopses or bug reports in
any of the runs below: `pstore` stayed empty and `dmesg` had no
`Oops`/`BUG`/`CFI failure`/`scheduling while atomic` lines.

## December 2026 — kernel build #17, wlan.ko md5 `38bfd4b9221b2cd1ed67ea0db18b0982`, Magisk module v2.5

### Monitor mode channel reporting (patch 0012)

| Test | Result | Numbers |
|------|--------|---------|
| `iw dev wlan0 info` in monitor mode | **PASS** | `type monitor`, `channel 6 (2437 MHz), width: 20 MHz` |
| `iw dev wlan0 set channel 6` | **PASS** | sets the channel, reported back immediately |
| `SIOCGIWFREQ` on `wlan0` (what aircrack-ng calls) | **PASS** | `m=2437 e=6 i=6` (2437 MHz, channel 6) |
| `aireplay-ng -9` without `--ignore-negative-one` | **PASS** | `Injection is working!`, **30/30 = 100%** |
| `aireplay-ng -9 -e <SSID> -a <BSSID>` against the owner's AP on channel 11 | **PASS** | `Waiting for beacon frame ... on channel 11`, **30/30 = 100%** |
| `aireplay-ng -0 5` without flags | **PASS** | frames sent, TX counter grows |
| Monitor mode with the Wi-Fi framework running | **PASS** | interface up, carrier on, RX + TX |
| Monitor mode after `svc wifi disable` | **PASS** | same results |
| Back in STA mode after monitor mode | **PASS** | scanning works (22–24 BSS), driver reports channel again after re-entry |

### Driver at boot (Magisk module v2.4/v2.5, 7 boots)

| Test | Before (v2.3) | After (v2.5) |
|------|---------------|--------------|
| Wi-Fi framework start failures (`CMD_STA_START_FAILURE`) per boot | 2 | **0** |
| Patched driver loaded at | 41 s (manual fallback) | **4.7–5.6 s** (post-fs-data.sh) |
| `wpa_supplicant` first started at | 44.6 s | **15–21 s** |
| Another driver already loaded (simulated with an older build without the marker parameter) | not handled | unloaded at 4.7 s, patched driver loaded at 5.0 s, 0 failures |
| Module file that does not fit the kernel (vermagic check) | not handled | loaded driver left alone; log: `wlan.ko was built for [], this kernel is [...] - leaving the loaded driver alone` |
| Manual swap while the system runs (`rmmod wlan` → `insmod`) | — | `unloaded the previously loaded wlan.ko` → `patched wlan.ko loaded` in 1 s, saved copy of the previous driver kept |

### KeX desktop (TigerVNC + XFCE in the chroot)

| Test | Result | Numbers |
|------|--------|---------|
| KeX autostart at boot | **PASS** | `kex: running after attempt 1` (3 of 3 boots) |
| Desktop drawn (screenshot taken over VNC) | **PASS** | Kali wallpaper, dark panel with `Applications`, desktop icons; before: black screen when started outside of boot |
| `tigervncconfig` window ("VNC config") | **PASS** | gone; clipboard helper runs with `-nowin` |
| Screensaver blanking (default is 5 minutes) | **PASS** | after 5.7 minutes without input no screensaver window exists |
| System D-Bus for the session | **PASS** | `dbus-daemon --system` running; no `Could not connect` errors in the session log |
| VNC server exposure | **PASS** | listens on `127.0.0.1:5901` only |

### Handshake capture on the owner's access point (channel 11)

`airodump-ng -c 11 --bssid <BSSID>` captured the 4-way handshake of a client
after a 2-frame broadcast deauth (`WPA (1 handshake)` in `aircrack-ng`). A
deauth aimed at a single client that was associated on another band had no
effect. The capture file was deleted after the check.

### Installation procedure

A boot image built from the stock Magisk-patched `boot.img` of the phone
(`magiskboot unpack`, replace `kernel` with the raw `Image`, `magiskboot repack`)
was flashed with fastboot and booted: kernel `#17 SMP PREEMPT Thu Oct 15
02:49:01 CEST 2026`, Magisk intact, patched driver loaded, 0 Wi-Fi framework
failures, KeX up.

### Not verified

- Suspend/resume with the driver loaded from early boot: with the USB cable
  attached the USB controller refuses to suspend (`msm-dwc3: Abort PM suspend`).
- A physically clean second phone: the "another driver is loaded" case was
  exercised on the same phone with a preloaded older build of the module.
- External USB Wi-Fi adapters (the drivers are built in).

## October 2026 — monitor injection, wlan.ko v12 (md5 `e2c53688de505d4f4da0ee5e210bf81a`)

Module under test: `wlan-inject-v12.ko`, vermagic `4.19.325-cip136-st20-g2af5306961ae`.
Test APs (2.4 GHz ch 1): `AP-A` <BSSID-A> (-71 dBm), `AP-B`
<BSSID-A2> (-71 dBm), `<neighbour AP>` <BSSID> (-91 dBm).
Tools: Kali chroot aircrack suite (`aireplay-ng -9`, `airodump-ng`).
Baseline module for before/after: pre-RAW build (md5 `6a013ca8…`).

### Task 1 — Injection success rate (RAW encap)

| Test | Result | Numbers |
|------|--------|---------|
| Baseline 3x `aireplay-ng -9` (old module, no RAW encap) | DONE | 0% / 0/30 = 0% / 6/30 = 20%; historical best 1/11 = 9% |
| RAW encap applied at hidden-vdev creation | PASS | dmesg: `injection tx vdev ready, vdev_id=1` + `TX encap type 0 set on vdev 1, status=0` |
| After (RAW `inj_encap_type=0`, channel-aligned), 3x `-9` | **PASS** | AP-A **30/30 = 100%**, AP-B **30/30 = 100%**, ping RTT 4.0/14.4/24.4 ms |
| In-build A/B: ETHERNET (`inj_encap_type=2`), same boot/channel | PASS (no diff) | AP-A **30/30 = 100%**, AP-B **30/30 = 100%** |
| A/B conclusion | INFO | 9% -> 100% is driven by **channel alignment**; RAW vs Ethernet identical at the 100% ceiling. RAW kept as default |
| Runtime encap switch without reload | PASS | `echo N > /sys/module/wlan/parameters/inj_encap_type` re-applies on next frame batch (used for A/B) |
| Weak AP (-91 dBm) | RF-LIMITED | 0-5/30 (phone TX power asymmetry, not an injection defect) |

### Task 2 — Stress / stability

| Test | Result | Numbers |
|------|--------|---------|
| 10 consecutive `aireplay-ng -9` runs | **PASS** | 10/10 completed, 0 panics, 0 TX errors; AP-A+AP-B **30/30 = 100% in every run**; TX 1716 -> 5226 (3510 frames) |
| Deauth flood (100+ frames required) | **PASS** | **25,600 frames** injected per flood (TX +25600 in ~100 s), run on v11 and again on v12 |
| Flood dmesg danger grep | **PASS** | empty: no `scheduling while atomic`, `BUG:`, `Mgmt desc empty`, `Oops`, `cnss_recovery`, `mhi_process_sfr` |
| Descriptor-pool leak check | **PASS** | ~57k total injected frames on one hidden vdev across the session; no `Mgmt desc empty for id 0`, no TX stall |
| 30-min soak: 6 x `-9` @ 5 min apart, monitor up | **PASS** | 6/6 cycles OK, no danger lines in any cycle, cycle 6 still **30/30 = 100%**; TX delta 2058, RX delta 115,216; no leaks/stalls |

### Task 3 — Regression

| Test | Result | Numbers |
|------|--------|---------|
| Monitor RX (airodump 8-15 s) | **PASS** | 27-30 APs per capture |
| STA round-trip: `echo 0 > con_mode` + `svc wifi enable` | **PASS** (after v12 fix) | WiFi client **connected** to AP-A 5 GHz (866 Mbps VHT, DHCP, internet VALIDATED); `dumpsys wifi`: `L3ConnectedState` |
| Crash-path `con_mode 4->0` with hidden vdev present | **PASS** (after v12 fix) | rc=0, continuous uptime, no panic (2 full cycles + 1 extra switch = 3 clean transitions) |
| Monitor re-entry `0->4` (twice) | **PASS** | fresh hidden vdev created each time (cache invalidation works), injection back to **30/30 = 100%** |
| Module reload cycle (reboot -> load -> monitor -> inject) | **PASS** | insmod, then monitor + inject **100%** (3/3 runs 30/30), STA + monitor again all clean |
| Bluetooth stack up | **PASS** | `bluetooth_on=1`, `state: ON`, `Bluetooth crashed 0 times` |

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

### Operational findings

1. **Channel alignment dominates the injection success rate.** `aireplay-ng -9`
   only probes APs heard on the monitor radio's current channel. Pin the channel
   first (`airodump-ng -c <N> wlan0` for a few seconds, or
   `iw dev wlan0 set channel <N>`), then target APs on that channel.
   Same-channel strong APs answer 30/30 = 100%; APs at ~-90 dBm stay near 0%
   (phone TX power limit).
2. **Monitor RX dies after `ip link set wlan0 down` + `up`.** Revive by setting
   the channel (`airodump-ng -c` or `iw dev wlan0 set channel`).
3. `aireplay-ng -9` immediately after re-entering monitor mode may see 0 APs and
   send a single probe; set the channel first and it behaves normally (100%).

### Usage sequence

Enable monitor + inject (driver is loaded automatically at boot by the Magisk module):
```
su
svc wifi disable                                          # keep the framework out of the way
ip link set wlan0 down
echo 4 > /sys/module/wlan/parameters/con_mode             # monitor mode
ip link set wlan0 up
airodump-ng -c <CH> wlan0                                 # pin the channel, Ctrl-C after a few seconds
aireplay-ng -9 wlan0                                      # injection test, no extra flags needed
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
