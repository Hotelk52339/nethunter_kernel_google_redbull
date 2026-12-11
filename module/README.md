# nh_internal_bt — Magisk module (v2.9)

Companion module of the NetHunter kernel for Google Pixel 4a 5G (`bramble`) on
LineageOS 23.2. At every boot it puts the patched Wi-Fi driver in place, prepares
the Kali chroot for KeX, sets up internal Bluetooth and HID. The phone behaves
like stock between uses.

## Requirements

- Google Pixel 4a 5G (`bramble`) on LineageOS 23.2 with this repository's kernel
  (`uname -r` is `4.19.325-cip136-st20-g2af5306961ae`, same as stock; the
  internal Bluetooth scripts need the `hci_qca`/`btqca` patches of the kernel).
- Magisk.
- The NetHunter app with a Kali chroot at `/data/local/nhsystem/kali-arm64` for
  the Bluetooth and HID features, the KeX preparation and the `airmon-ng`/wifite
  wrappers; everything else works without it.

## Installation

Flash `nhbt-module-v2.9.zip` from the Magisk app (Modules → Install from
storage) and reboot, or from a computer:

```
adb push nhbt-module-v2.9.zip /data/local/tmp/
adb shell su -c 'magisk --install-module /data/local/tmp/nhbt-module-v2.9.zip'
adb reboot
```

To build the zip yourself: store the files of this directory at the zip root
(forward-slash entry names, `.sh` files executable), `wlan-inject-FINAL.ko` as
`system/vendor/lib/modules/wlan.ko` and `hid-keyboard-arm64` as
`system/xbin/hid-keyboard` (executable). No `META-INF` is needed.

## What runs at boot

1. `post-fs-data.sh` — before the Wi-Fi framework starts:
   - if the patched driver is already loaded: nothing to do;
   - if another `wlan` driver is loaded: keep a copy of it as `stock-wlan.ko`,
     `rmmod wlan`, then `insmod` the patched one;
   - if no driver is loaded: `insmod` the patched one;
   - if the patched driver does not load, the previous one is loaded again;
   - the driver is only replaced when the vermagic of `wlan.ko` equals
     `uname -r`. After a ROM update that changes the kernel, the stock driver is
     left alone and Wi-Fi keeps working.
   Log: `/data/local/tmp/nhbt-early.log`.
2. `service.sh` — after boot: fallback for the driver (swap with Wi-Fi off),
   safe `usbarsenal`, HID fixes, NetHunter app buttons, chroot preparation,
   wrappers. Logs: `/data/local/tmp/nh-bt-boot.log` (setup),
   `/data/local/tmp/nhbt-boot.log` (driver).
3. `nhbt-kex-setup.sh` (inside the chroot, run by `service.sh`): screensaver and
   screen lock off, session helper for every KeX desktop. It never starts a
   server: KeX is started by the NetHunter app (KeX Manager → Start VNC, or at
   boot with "Enable VNC at boot").

## Internal Bluetooth

NetHunter buttons (Android side, in `/data/local/tmp`):

| Button | What it does |
|--------|--------------|
| `BT: Start Internal` | hands the controller to the Kali chroot: stops Android Bluetooth, loads the firmware, brings `hci0` up with LE, starts BlueZ, checks the controller with 5 commands after short pauses. About 10 s with kernel build #24; already running: 0 s |
| `BT: Scan Devices` | BLE scan and classic inquiry, about 15 s; every device with its best signal and its own name; every discovery is stopped cleanly, so the next scan cannot run into "Busy" |
| `BT: Status` | `hci0`, whether the controller answers, settings, address, BlueZ |
| `BT: Stop (restore Android BT)` | back to Android Bluetooth (about 2 s) |
| `BT: DoS Flood (input MAC)` | `l2ping` flood; refuses to run without a target address |

Kali Bluetooth and Android Bluetooth exclude each other (one chip). With the
kernel of release v2.8 and later the driver keeps the controller awake while Kali uses
it (`/sys/module/hci_uart/parameters/keepalive`, switched by the scripts). With
the earlier kernel `#17` the scripts start a keep-alive process in the chroot
instead (`nh-bt-ka.sh`); the start then takes about 20 s.

## `airmon-ng` and `wifite` in the chroot

Monitor mode on the internal chip is a driver-wide mode: `wlan0` disappears and
is created anew. With Android Wi-Fi on at that moment, the framework records a
"WifiNative Failure" and takes a bug report. `service.sh` therefore installs two
wrappers into `/usr/local/sbin` of the chroot:

- `airmon-ng start <internal adapter>`: Android Wi-Fi off first (when it was on),
  then the real `airmon-ng`. `airmon-ng stop <internal adapter>`: the real
  `airmon-ng` first, then Android Wi-Fi on again.
- `wifite`: takes the internal adapter out of monitor mode when wifite exits, if
  this run switched it on, so Android Wi-Fi comes back.

USB adapters and all other calls go to the real programs unchanged.

The NetHunter button `WiFi auto (on/off)` switches this handling off and on
again (one press toggles, the state survives reboots; default on). With it off,
the wrappers behave exactly like the real programs, and Android Wi-Fi has to be
switched off by hand before monitor mode.

## HID

- `usbarsenal` of the app is replaced with a safe version: idempotent, retries
  the bind, never removes functions, and leaves `/dev/hidg0` and `/dev/hidg1`
  with mode 666, which the app requires before it starts an attack.
- `/system/xbin/hid-keyboard` is provided (Enter and the special keys of the
  HID payloads).
- The HID attack generator of the app (`/usr/bin/hid-all.py` in the chroot and
  `keyseed.py` in `/sdcard/nh_files/modules`) is written for Python 2 and
  stopped with an error at the first character on Python 3. `service.sh`
  installs fixed copies while the old code is found; the originals stay as
  `.orig`. The US key table of `keyseed.py` also typed an underscore as a
  minus (no shift key); the fixed copy corrects it.
- The keyboard layout chosen in the app has to be the layout of the target
  computer. HID and ADB at the same time is not supported (connect ADB over
  Wi-Fi first).

## Files

| File | Purpose |
|------|---------|
| `module.prop` | module metadata |
| `post-fs-data.sh` | loads the patched Wi-Fi driver before the Wi-Fi framework starts |
| `service.sh` | idempotent boot setup (driver fallback, safe usbarsenal, HID fixes, app buttons, chroot preparation, wrappers) |
| `system/vendor/lib/modules/wlan.ko` | patched qcacld-3.0 driver (monitor mode, frame injection, channel reporting); shipped as `wlan-inject-FINAL.ko`, md5 `38bfd4b9221b2cd1ed67ea0db18b0982` |
| `hid-keyboard-arm64` | installed as `/system/xbin/hid-keyboard` |
| `hid-all.py`, `keyseed.py` | fixed HID attack generator (see HID) |
| `usbarsenal-safe.sh` | safe USB HID Arsenal |
| `nhbt-airmon-ng.sh`, `nhbt-wifite.sh` | installed as `/usr/local/sbin/airmon-ng` and `/usr/local/sbin/wifite` (see above) |
| `nh-wifi-auto.sh` | the NetHunter button `WiFi auto (on/off)`: toggles `/etc/nh_internal_bt/wifi-auto` in the chroot |
| `nhbt-kex-setup.sh` | prepares the chroot for KeX sessions |
| `uninstall.sh` | removes the wrappers, the switch file and the Bluetooth helpers from the chroot when the module is removed |
| `nh-bt-start.sh` / `nh-bt-stop.sh` | switch between Android Bluetooth and internal Kali Bluetooth (classic + BLE on the WCN3998) |
| `nh-bt-attach.py`, `nhbt-up.sh` | UART attach and bring-up on the Kali side |
| `nh-bt-ka.sh` | keep-alive process of the chroot, only used with kernel build #17 |
| `nh-bt-scan.sh`, `nh-bt-scan-inner.sh`, `nh-bt-state.sh`, `bt-dos.sh` | scan / status / L2 ping flood helpers |
| `xfce4-panel.xml` | initial panel layout for the KeX desktop |

## What the module changes on the device

- `/vendor/lib/modules/wlan.ko` is replaced through the Magisk overlay only.
  The module never writes to the `/vendor` partition.
- The NetHunter app's `usbarsenal` script is replaced with the safe version
  (the first installed version is kept at `/data/local/tmp/usbarsenal.orig`)
  and six custom commands are added (`BT: Start Internal`, `BT: Scan Devices`,
  `BT: DoS Flood (input MAC)`, `BT: Status`, `BT: Stop (restore Android BT)`,
  `WiFi auto (on/off)`).
- Inside the chroot: `/usr/local/sbin/airmon-ng` and `/usr/local/sbin/wifite`
  (wrappers), the Bluetooth helpers in `/usr/local/lib/nh-internal-bt`,
  `systemd-machine-id-setup` is diverted to a stub, the panel layout is
  installed once, the screensaver and the screen lock are disabled, and
  `~/.config/autostart/nhbt-kex-session.desktop` is created.
- While internal Bluetooth runs: a copy of `/vendor/firmware` with the
  controller firmware under `qca/` is bind-mounted over `/vendor/firmware`
  (`/data/local/tmp/nhfw-overlay`), and Android Bluetooth is off.
- To skip the HID, app-button and chroot setup for one boot: create
  `/data/local/tmp/nh-bt-OFF` (the Wi-Fi driver is still put in place).

## Uninstall

Remove the module in the Magisk app and reboot: `uninstall.sh` takes the
wrappers, the switch file and the Bluetooth helpers out of the chroot. The
original `usbarsenal` is restored with
`cp /data/local/tmp/usbarsenal.orig /data/data/com.offsec.nethunter/scripts/usbarsenal`;
the HID generator is restored from the `.orig` files, the app buttons stay
until they are deleted in the app.
