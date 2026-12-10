# nh_internal_bt — Magisk module (v2.5)

Companion module of the NetHunter kernel for Google Pixel 4a 5G (`bramble`) on
LineageOS 23.2. At every boot it puts the patched Wi-Fi driver in place, starts
the KeX desktop, sets up internal Bluetooth for the Kali chroot and installs the
HID helpers. The phone behaves like stock between uses.

## Requirements

- Google Pixel 4a 5G (`bramble`) on LineageOS 23.2 with this repository's kernel
  (`uname -r` is `4.19.325-cip136-st20-g2af5306961ae`, same as stock; the
  internal Bluetooth scripts need the `hci_qca`/`btqca` patches of the kernel).
- Magisk.
- The NetHunter app with a Kali chroot at `/data/local/nhsystem/kali-arm64`
  (KeX autostart and the Bluetooth buttons need it; everything else works
  without it).

## Installation

Flash `nhbt-module-v2.5.zip` from the Magisk app (Modules → Install from
storage) and reboot, or from a computer:

```
adb push nhbt-module-v2.5.zip /data/local/tmp/
adb shell su -c 'magisk --install-module /data/local/tmp/nhbt-module-v2.5.zip'
adb reboot
```

To build the zip yourself: store the files of this directory at the zip root
(forward-slash entry names) and `wlan-inject-FINAL.ko` as
`system/vendor/lib/modules/wlan.ko`. No `META-INF` is needed.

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
   safe `usbarsenal`, NetHunter app buttons, chroot fixes, KeX autostart.
   Log: `/data/local/tmp/nh-bt-boot.log`, driver log `/data/local/tmp/nhbt-boot.log`.
3. `nhbt-kex.sh` (inside the chroot, started by `service.sh`): system D-Bus,
   screensaver off, then `vncserver :1` in a clean environment. The desktop is
   reachable on `127.0.0.1:5901` only.
   Log: `/data/local/tmp/nhbt-kex.log`.

## Files

| File | Purpose |
|------|---------|
| `module.prop` | module metadata |
| `post-fs-data.sh` | loads the patched Wi-Fi driver before the Wi-Fi framework starts |
| `service.sh` | idempotent boot setup (driver fallback, HID, app buttons, chroot fixes, KeX autostart) |
| `system/vendor/lib/modules/wlan.ko` | patched qcacld-3.0 driver (monitor mode, frame injection, channel reporting); shipped as `wlan-inject-FINAL.ko`, md5 `38bfd4b9221b2cd1ed67ea0db18b0982` |
| `nhbt-kex.sh` | starts the KeX VNC server with a clean environment |
| `nh-bt-start.sh` / `nh-bt-stop.sh` | switch between Android Bluetooth and internal Kali Bluetooth (classic + BLE on the WCN3998) |
| `nh-bt-attach.py`, `nhbt-up.sh` | UART attach and bring-up on the Kali side |
| `nh-bt-ka.sh` | keepalive daemon (the WCN3998 Bluetooth core sleeps after ~100 ms idle) |
| `nh-bt-scan.sh`, `nh-bt-scan-inner.sh`, `nh-bt-state.sh`, `bt-dos.sh` | scan / status / L2 ping flood helpers (the flood refuses to run without an explicit target MAC) |
| `usbarsenal-safe.sh` | safe USB HID Arsenal: idempotent, retries the bind, never panics the kernel |
| `xfce4-panel.xml` | initial panel layout for the KeX desktop |

## What the module changes on the device

- `/vendor/lib/modules/wlan.ko` is replaced through the Magisk overlay only.
  The module never writes to the `/vendor` partition.
- The NetHunter app's `usbarsenal` script is replaced with the safe version
  (the original is kept at `/data/local/tmp/usbarsenal.orig`) and five custom
  commands are added (`BT: Start Internal`, `BT: Scan Devices`,
  `BT: DoS Flood (input MAC)`, `BT: Status`, `BT: Stop (restore Android BT)`).
- Inside the chroot: `systemd-machine-id-setup` is diverted to a stub, the
  panel layout is installed once, the screensaver and the screen lock are
  disabled, and `~/.config/autostart/nhbt-kex-session.desktop` is created.
- To skip the HID, app-button, chroot and KeX setup for one boot: create
  `/data/local/tmp/nh-bt-OFF` (the Wi-Fi driver is still put in place).

## Uninstall

Remove the module in the Magisk app and reboot. The original `usbarsenal` is
restored with `cp /data/local/tmp/usbarsenal.orig /data/data/com.offsec.nethunter/scripts/usbarsenal`
(the app buttons stay until they are deleted in the app).
