# nh_internal_bt — Magisk module (v2.1)

Magisk module for the NetHunter kernel in this repo, on Google Pixel 4a 5G
(`bramble`) with LineageOS 23.2. The phone stays 100% stock after boot; the
internal Bluetooth stack is switched to Kali on demand from the NetHunter app
buttons.

## Contents

| File | Purpose |
|------|---------|
| `module.prop` | module metadata |
| `service.sh` | idempotent boot setup: deploys helper scripts to `/sdcard/Download`, installs the safe `usbarsenal`, adds the NetHunter app buttons, chroot/machine-id/XFCE fixes |
| `nh-bt-start.sh` / `nh-bt-stop.sh` | on-demand switch Android BT <-> internal Kali BT (classic + BLE on the stock WCN3998) |
| `nh-bt-attach.py` | UART attach for the Kali side |
| `nh-bt-ka.sh` | keepalive daemon (50 ms pings — the WCN3998 BT core sleeps after ~100 ms idle) |
| `nh-bt-scan.sh` / `nh-bt-scan-inner.sh` / `nh-bt-state.sh` / `bt-dos.sh` | scan / status / DoS helpers |
| `usbarsenal-safe.sh` | safe USB HID Arsenal (v3: idempotent, retry logic, panic-free) |
| `xfce4-panel.xml` | Kali desktop panel fix |
| `wlan-inject-FINAL.ko` | the tested WiFi module with monitor-mode frame injection (md5 `e2c53688de505d4f4da0ee5e210bf81a`) |

## Installation

1. Install the module files into the Magisk module directory:

   ```
   adb push module/* /data/adb/modules/nh_internal_bt/
   ```

   (or flash a zip built from this directory). Reboot; `service.sh` runs at
   every boot and is safe to re-run.

2. **WiFi module:** copy the injection-enabled WiFi module where Magisk
   overlays it over the stock file:

   ```
   adb push module/wlan-inject-FINAL.ko /data/adb/modules/nh_internal_bt/system/vendor/lib/modules/wlan.ko
   ```

   After reboot this replaces `/vendor/lib/modules/wlan.ko`. On this setup
   `wlan.ko` does **not** auto-load after reboot — load it manually when
   needed:

   ```
   su
   svc wifi enable                 # wait ~25s, then if /sys/module/wlan is absent:
   insmod /vendor/lib/modules/wlan.ko
   ```

   Verify the copy: md5 of the deployed `wlan.ko` must be
   `e2c53688de505d4f4da0ee5e210bf81a`.

## Usage

Use the NetHunter app buttons added by `service.sh`:

- `BT: Start Internal` — switch the internal chip to Kali BT (starts the keepalive)
- `BT: Scan Devices`
- `BT: DoS Flood (input MAC)`
- `BT: Status`
- `BT: Stop (restore Android BT)`

WiFi monitor mode and injection commands are in the top-level `README.md`
(`con_mode=4`; pin the AP channel first with `airodump-ng -c <CH> wlan0`).

Internal Kali BT and Android BT are mutually exclusive (shared WCN3998 chip).
