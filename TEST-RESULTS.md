# TEST-RESULTS — NetHunter kernel for Pixel 4a 5G (bramble), LineageOS 23.2

Measured on a Google Pixel 4a 5G (`bramble`) with LineageOS 23.2 (nightly
20261010), Magisk 30.7 and the Kali NetHunter chroot. The access points belong
to the owner of the device. No kernel panic, oops or bug report occurred in any
of the runs: `pstore` stayed empty and `dmesg` showed no
`Oops`/`BUG`/`CFI failure`/`scheduling while atomic`.

## December 2026 — module v2.9 (same kernel `#24`): scan list and underscore

| Test | Before (module v2.8) | After |
|------|----------------------|-------|
| Classic device in `BT: Scan Devices` | signal column showed `flags` | **PASS**: `-71 dBm` and the name of the one classic device nearby |
| Device that reports again when its name arrives | its name was shown next to another device (in 2 of 3 recorded scans) | **PASS**: 3 of 3 scans, each list equal to a reference computed from the discovery file of that scan |
| Underscore in the app's own HID command (US layout) | typed as `-` | **PASS**: typed as `_` |
| 264 characters (all printable ASCII) typed through the two HID paths of the app, received on a computer and compared character by character | attacks path **PASS** 3 of 3; own-command path: `_` wrong | **PASS** 2 of 2, one run per path |
| Upgrade v2.8 → v2.9: the corrected key table is installed at the next boot | — | **PASS**: `hid: fixed copy installed` in the boot log, file identical to the module |
| Script checks: key table (95 characters), list of 10 recorded discoveries, table replacement at boot | 11 of 16 checks fail | **16 of 16 pass** in WSL (gawk) and in the chroot of the phone (mawk) |
| `BT: Start Internal`, first start after a boot | — | 11–12 s in 5 of 6 boots; **31 s in 1 of 6**: one `command 0x0c03 tx timeout` after the firmware download, recovered by the reset retry of the driver; later starts in the same boot 8 s |
| Kernel | — | no panic or oops |

## December 2026 — kernel build #24, module v2.8: internal Bluetooth and HID

Same phone, boot with kernel `#24 SMP PREEMPT Thu Dec 10 23:27:31 CET 2026`:
patched driver at 5 s, 0 Wi-Fi framework failures, 0 kernel errors.

### Internal Bluetooth: the buttons of the NetHunter app

| Test | Before (kernel `#17`, module v2.7) | After |
|------|------------------------------------|-------|
| `BT: Start Internal` | 80–137 s; the first attempt failed in 2 of 3 runs | **8–11 s, 8 of 8 runs**; the controller answers 5 test commands after pauses of 0.15–2.5 s |
| `BT: Start Internal` while it already runs | went through the whole start again | **0 s**, "already running" |
| A command 0.15–1.8 s after the previous one | lost in 7 of 7 cases (the controller sleeps after 100–150 ms) | **PASS**: no wake-up needed, the driver keeps the controller awake |
| Command after a classic inquiry, 3–19 s later | controller unreachable from then on | **PASS**, 8 of 8 probes (twice) |
| 30 s without traffic, then a command | not reliable | **PASS** |
| `BT: Scan Devices` | "Busy" after the first scan; the classic list never printed | **15 s** (8 s each for BLE and classic), **18 of 18 scans**, 18–23 BLE devices each |
| Scan right after a scan that was killed (`timeout`) | "Busy" | **PASS**, recovers by itself |
| Stop → start → scan, three cycles | first attempt failed in 2 of 3 cycles | **3 of 3 cycles** (twice): stop 2 s, start 8–9 s, Android Bluetooth on again each time |
| Kernel log over all runs of this section | 25–29 `command ... tx timeout` per run | **0** `tx timeout`, 0 wake errors, 0 `unknown connection handle` |
| Kernel | — | no panic or oops, `pstore` empty |

Module v2.8 on the earlier kernel `#17` (no driver change; the module then
keeps the controller awake itself): start 20–23 s (3 of 3), 4 of 4 scans,
2 of 2 stop/start cycles, 0 kernel errors.

### Bluetooth Arsenal of the app (commands issued through `bootkali custom_cmd`)

| Command of the Arsenal | Result |
|-----------------------|--------|
| `hciconfig \| grep hci`, `hciconfig hci0 \| grep 'UP RUNNING'`, address, class, name | `hci0`, `UP RUNNING`, address and name shown |
| `service dbus status`, `service bluetooth status` | both running |
| `hciconfig hci0 down`, `hciconfig hci0 up noscan` | `DOWN`, then `UP RUNNING` |
| `bluetoothctl show` | controller listed (Qualcomm, BlueZ 5.87) |
| `l2ping -i hci0 -c 1 <address that does not answer>` | `Can't connect: Host is down` after the 5 s page timeout |
| `sdptool -i hci0 browse <own address>` | `Connection refused` (answered by the controller) |
| `spooftooph -i hci0 -n NH-Test`, `-c 0x260404` | name and class changed, restored afterwards |
| `bluelog -i hci0 -ncqo /root/blue.log` (8 s) | runs and finishes |
| Controller and kernel log afterwards | answering; 0 `tx timeout`, 0 kernel errors |

### HID

| Test | Before (module v2.7) | After |
|------|----------------------|-------|
| USB Arsenal → HID: `/dev/hidg0`, `/dev/hidg1` | mode 600 (the app starts an attack only at 666) | both **666**, the app's check passes |
| `hid-keyboard` (Enter and special keys) | not in the path of the root shell | `/system/xbin/hid-keyboard` |
| HID attack generator of the app (`hid-all.py`) | stops with `KeyError: b'c'` at the first character; only the Windows key reached the target | complete script: 194 lines, 0 errors |
| Reports typed through `/dev/hidg0` reach the computer | — | **PASS**: exact keys received |
| Real attack path of the app (`bootkali hid-cmd --us`) against a computer with a harmless payload | opened a console, nothing typed | **PASS**: console opened, command executed, file created, console closed |
| DuckHunter HID converter | — | **PASS**: uses `/system/xbin/hid-keyboard` |
| Back to normal USB (`reset`) | — | **PASS** in every run, ADB returns |

### Not verified

- BadBT, CarWhisperer and rfcomm: need a second Bluetooth device.
- The HID attacks were run against one computer (Windows 11).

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
