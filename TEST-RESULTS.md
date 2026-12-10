# TEST-RESULTS — NetHunter kernel for Pixel 4a 5G (bramble), LineageOS 23.2

Measured on a Google Pixel 4a 5G (`bramble`) with LineageOS 23.2 (nightly
20261010), Magisk 30.7 and the Kali NetHunter chroot. The access points belong
to the owner of the device. No kernel panic, oops or bug report occurred in any
of the runs: `pstore` stayed empty and `dmesg` showed no
`Oops`/`BUG`/`CFI failure`/`scheduling while atomic`.

## December 2026 — kernel build #17, `wlan.ko` md5 `38bfd4b9221b2cd1ed67ea0db18b0982`, module v2.5 to v2.7

### Monitor mode and channel reporting (patch 0012)

| Test | Result | Numbers |
|------|--------|---------|
| `iw dev wlan0 info` in monitor mode | **PASS** | `type monitor`, `channel 6 (2437 MHz), width: 20 MHz` |
| `iw dev wlan0 set channel 6` | **PASS** | sets the channel, reported back immediately |
| `SIOCGIWFREQ` on `wlan0` (what aircrack-ng calls) | **PASS** | `m=2437 e=6 i=6` (2437 MHz, channel 6) |
| `aireplay-ng -9` without `--ignore-negative-one` | **PASS** | `Injection is working!`, **30/30 = 100%** |
| `aireplay-ng -9 -e <SSID> -a <BSSID>` against the owner's AP on channel 11 | **PASS** | `Waiting for beacon frame ... on channel 11`, **30/30 = 100%** |
| `aireplay-ng -0 5` without flags | **PASS** | frames sent, TX counter grows |
| Monitor mode with the Wi-Fi framework running, and after `svc wifi disable` | **PASS** | interface up with carrier in both cases; the injection test above ran with the framework running |
| Back in STA mode after monitor mode | **PASS** | scanning works (22–24 BSS) |
| Handshake capture on the owner's AP (channel 11) | **PASS** | 4-way handshake captured after a 2-frame broadcast deauth; capture file deleted |

### Driver at boot (module v2.4/v2.5, 8 boots; modules v2.6 and v2.7, 5 more boots with the same result)

| Test | Before (module v2.3) | After |
|------|----------------------|-------|
| Wi-Fi framework start failures (`CMD_STA_START_FAILURE`) per boot | 2 | **0** |
| Patched driver loaded at | 41 s (manual fallback) | **4.7–5.6 s** |
| `wpa_supplicant` first started at | 44.6 s | **15–21 s** |
| Another `wlan` driver already loaded (simulated with an older build without the marker parameter) | not handled | unloaded at 4.7 s, patched driver loaded at 5.0 s, 0 failures (2 boots) |
| Module file that does not fit the kernel (vermagic check) | not handled | loaded driver left alone, no swap |
| Driver swap on a running system (`rmmod wlan` → `insmod`) | — | done in 1 s, copy of the previous driver kept |

### KeX desktop (TigerVNC + XFCE in the chroot, module v2.6 and v2.7)

The module does not start KeX; the NetHunter app does.

| Test | Result | Numbers |
|------|--------|---------|
| Boot with "Enable VNC at boot" off | **PASS** | no VNC server after the boot (4 boots) |
| Start VNC (the app's command) | **PASS** | session up, desktop drawn (screenshot over VNC) |
| "Enable VNC at boot" on, boot | **PASS** | session started by the app; 9 of 9 checks |
| Desktop drawn (screenshot taken over VNC) | **PASS** | Kali wallpaper, dark panel with `Applications`, desktop icons |
| `tigervncconfig` window ("VNC config") | **PASS** | gone; clipboard helper runs with `-nowin` |
| Screensaver blanking (default is 5 minutes) | **PASS** | no screensaver window after 5.7 minutes without input (module v2.4, same settings file) |
| System D-Bus for the session | **PASS** | running in both kinds of session; no `Could not connect` errors in the session log |
| VNC server exposure | **PASS** | loopback only with "Localhost only" on in KeX Manager |

### Android Wi-Fi around monitor mode (`airmon-ng` / wifite wrappers, module v2.6 and v2.7)

| Test | Result | Numbers |
|------|--------|---------|
| `airmon-ng start wlan0` with Android Wi-Fi on | **PASS** | Wi-Fi switched off before the switch; no interface-loss lines from `wpa_supplicant` |
| `airmon-ng stop wlan0` | **PASS** | Android Wi-Fi on again, `wlan0` managed |
| Android Wi-Fi off before `airmon-ng start` | **PASS** | stays off after `airmon-ng stop` |
| `airmon-ng` (list), `check`, `start <other adapter>`, `--version` | **PASS** | output identical to the real `airmon-ng`, Android Wi-Fi untouched |
| Monitor mode fails to start | **PASS** | Android Wi-Fi switched on again at once |
| Ctrl+C in wifite | **PASS** | monitor mode off, Android Wi-Fi on, no leftover process |
| Real wifite, interface chosen, interrupted during the scan | **PASS** | monitor mode on while running, Wi-Fi back after the exit |
| Monitor receive during the wifite scan | **PASS** | 15 access points on channel 11 in 14 s |
| `aireplay-ng -9 -e <owner's AP>` after the wifite start | **PASS** | 30/30 = 100% |
| `aireplay-ng -1 0` (fake authentication) against the owner's AP | refused by the AP | `Association denied (code 40)`, so wifite's PMKID step cannot work there |
| Kernel | **PASS** | no panic or oops, `pstore` empty, in all of these runs |
| Button `WiFi auto (on/off)`, switched off | **PASS** | wrappers pass everything to the real programs; Android Wi-Fi untouched; exit codes kept; no state written |
| Switched on again | **PASS** | automatic handling back: Wi-Fi off before the program, on again after it |
| Switched off while a monitor session of the wrapper is open | **PASS** | the memory of that session is dropped, nothing is switched on later |
| Button added by `service.sh`, default on | **PASS** | present after the boot; one press toggles |

### Installation procedure

A boot image built from the stock Magisk-patched `boot.img` of the phone
(`magiskboot unpack`, replace `kernel` with the raw `Image`, `magiskboot repack`)
was flashed with fastboot and booted: kernel `#17 SMP PREEMPT Thu Oct 15
02:49:01 CEST 2026`, Magisk intact, patched driver loaded, 0 Wi-Fi framework
failures, KeX up.

The NetHunter installer zip built from the registry entry
(`build.py -k bramble-los --sixteen --installer`, installed with
`magisk --install-module`) was flashed and booted as well. The boot image then
holds the release kernel plus the 4-byte `skip_initramfs` → `want_initramfs`
patch that AnyKernel3 applies to Magisk-patched images; it has no effect here
because the kernel command line has no `skip_initramfs`. Magisk ramdisk unchanged,
driver loaded at 5 s, 0 Wi-Fi framework failures, 0 kernel errors.

### Not verified

- Suspend/resume with the driver loaded from early boot: with the USB cable
  attached the USB controller refuses to suspend.
- A second, physically clean phone: the "another driver is loaded" case was
  exercised on the same phone with a preloaded older build of the module.
- External USB Wi-Fi adapters (the drivers are built in; the wrappers were
  tested with the internal chip only).
- Building the kernel from scratch with the commands in the README.
- wifite attacks: only the start, the scan and the exit were run. Fake
  authentication was refused by the test access point.

## October 2026 — frame injection, `wlan.ko` v12 (md5 `e2c53688de505d4f4da0ee5e210bf81a`)

Test APs on 2.4 GHz channel 1: `AP-A` <BSSID-A> (-71 dBm), `AP-B` <BSSID-A2>
(-71 dBm), `<neighbour AP>` <BSSID> (-91 dBm). Tools: `aireplay-ng -9`,
`airodump-ng` from the Kali chroot.

| Test | Result | Numbers |
|------|--------|---------|
| `aireplay-ng -9` without channel alignment (old build) | baseline | 0–20%, historical best 9% |
| `aireplay-ng -9`, channel pinned, RAW encapsulation (3 runs) | **PASS** | AP-A and AP-B **30/30 = 100%** each run |
| Same with Ethernet encapsulation (`inj_encap_type=2`) | **PASS** | identical: 30/30; RAW kept as default |
| Weak AP (-91 dBm) | RF limit | 0–5/30 (phone transmit power, not an injection defect) |
| 10 consecutive `aireplay-ng -9` runs | **PASS** | 10/10 completed, 30/30 every run, 0 errors |
| Deauth flood | **PASS** | 25,600 frames per flood, no panic, no leak |
| 30-minute soak (6 injection tests, monitor up) | **PASS** | 6/6 OK, last one still 30/30 |
| Monitor receive | **PASS** | 27–30 APs per capture |
| STA round-trip and `con_mode` 4↔0 with the injection vdev present | **PASS** | 3 clean transitions, reconnected at 866 Mbps |
| Android Bluetooth after the Wi-Fi tests | **PASS** | on, 0 crashes |

A panic found on the first `con_mode 4→0` transition (NULL event data in
`wma_mlme_vdev_notify_down_complete()`) was fixed in v12; see
[TECHNICAL-NOTES.md](docs/TECHNICAL-NOTES.md).
