# Technical notes

Short background for the changes in this repository. Measurements are in
[TEST-RESULTS.md](../TEST-RESULTS.md), the patch-by-patch list in
[patches/README.md](../patches/README.md).

## Wi-Fi monitor mode and frame injection (qcacld-3.0, WCN3998)

- Receiving works with the driver's own monitor mode (`con_mode=4`).
- The firmware drops management frames sent from a MONITOR-type vdev, so
  injection uses a hidden STA vdev (`wlan_inj%d`). It is created with the
  driver's own adapter API (`hdd_open_adapter()` + `hdd_start_adapter()`);
  creating it with raw WMI commands crashes the firmware.
- Transmit path: the monitor `ndo_start_xmit` queues the frame to a workqueue,
  which sends it through `wlan_mgmt_txrx_mgmt_frame_tx()`.
- Three bugs of the stock driver are fixed by patch `0009`:
  1. `wlan_mon_drv_ops` has no `.ndo_start_xmit`. The first frame after the
     carrier is raised called a NULL pointer (CFI failure, kernel panic).
  2. Sending from `ndo_start_xmit` directly sleeps in softirq and crashes the
     kernel, hence the workqueue. The frame is copied and freed once.
  3. `wma_mlme_vdev_notify_down_complete()` dereferenced NULL event data while
     the never-started injection vdev was torn down on leaving monitor mode.
- aircrack-ng hands frames to this interface without radiotap; the parser
  strips radiotap only when a valid radiotap header is present.
- TX encapsulation: module parameter `inj_encap_type` (0 = RAW, default;
  1 = Native WiFi; 2 = Ethernet; -1 = firmware default).
- Injection only reaches access points on the channel the monitor interface is
  on. Pin it first (`airodump-ng -c <CH>` or `iw dev wlan0 set channel <CH>`).
- Monitor reception stops after `ip link set wlan0 down` and `up` until the
  channel is set again.

## Monitor channel reporting (patch `0012`)

- The driver had no way to report the monitor channel: no cfg80211
  `.get_channel` op, and its own wext handler table masked the cfg80211 one, so
  `SIOCGIWFREQ` failed. aircrack-ng therefore saw channel -1 and required
  `--ignore-negative-one`.
- Fix: `wlan_hdd_get_mon_chan()` returns the channel recorded by the set paths
  (`sta_ctx->ch_info.channel`, fallback `adapter->mon_chan`);
  `wlan_hdd_cfg80211_get_channel()` fills a 20 MHz channel definition for
  nl80211 and `we_iw_get_freq()` answers `SIOCGIWFREQ`.
- Before any channel has been set, the query returns an error.

## Wi-Fi driver at boot (Magisk module)

- init loads `/vendor/lib/modules/wlan.ko` 3–5 s after boot and ignores
  failures. Magisk mounts module files only at the end of `post-fs-data`, and
  the Wi-Fi HAL starts right after that stage.
- Without the module's `post-fs-data.sh` the Wi-Fi framework failed twice on
  every boot of the developer's phone, and the framework turns Wi-Fi off after
  two such failures within an hour.
- `post-fs-data.sh` loads or swaps the patched driver before the HAL starts:
  driver at 4.7–5.6 s, no framework failures in eight boots.
- It acts only when the vermagic of `wlan.ko` equals `uname -r`, and it loads
  the previous driver again if the patched one does not load.

## Internal Bluetooth (`hci_qca` / `btqca`, WCN3998)

- Eight patches: line-discipline-safe `qca_soc_type()` lookup, WCN3998 version
  response parser, 30 s TLV download timeout, Command-Complete acknowledgement
  for the last TLV segment, `HCI_RESET` retry with an in-band-sleep wake-up,
  in-band sleep enabled in NVM, 3.2 Mbaud operating speed.
- The Bluetooth core sleeps after about 100 ms idle, so the module's keepalive
  daemon (pings every 50 ms) is mandatory.
- Android Bluetooth and Kali Bluetooth exclude each other (one chip).

## KeX desktop in the chroot

- The module does not start KeX. The NetHunter app does: KeX Manager → Start
  VNC, or at boot when "Enable VNC at boot" is ticked. The module only prepares
  the chroot.
- `vncserver` has to start in a clean environment: Android's
  `TMPDIR=/data/local/tmp` does not exist in the chroot and leaves XFCE
  without panel and desktop. The app starts it through `sudo`, which drops
  these variables.
- Kali's `/etc/X11/Xtigervnc-session` runs `/etc/X11/Xsession` (it does not
  use `~/.vnc/xstartup`) and shows a `tigervncconfig` window. The session
  helper installed by the module (`~/.config/autostart/nhbt-kex-session.desktop`)
  replaces it with `tigervncconfig -nowin` and starts the system message bus
  when nobody did; without the bus several desktop components fail with
  "Could not connect".
- The screensaver and the screen lock are disabled through the screensaver
  channel file (default: blank after 5 minutes).

## Android Wi-Fi and monitor mode (`airmon-ng` / wifite wrappers)

- Monitor mode on the internal chip is a driver-wide mode (`con_mode=4`):
  `wlan0`, `wlan1`, `p2p0` and `wifi-aware0` disappear and are created anew.
- If Android Wi-Fi is on at that moment, the framework loses its interface,
  records a "WifiNative Failure" and takes a bug report with a screenshot.
- The module installs `/usr/local/sbin/airmon-ng` and `/usr/local/sbin/wifite`
  in the chroot. For the internal adapter (driver `icnss`) the wrapper switches
  Android Wi-Fi off (`nsenter -t 1 -m`, Android's own `svc`) before the real
  `airmon-ng` runs, and on again after `airmon-ng stop`, when the chip is out
  of monitor mode. It remembers, per boot, whether it switched Wi-Fi off.
  Other adapters and calls are passed through.
- wifite leaves the adapter in monitor mode when it exits. Its wrapper takes
  the internal adapter out of monitor mode if this run switched it on.
- The NetHunter button `WiFi auto (on/off)` switches the handling off
  (`/etc/nh_internal_bt/wifi-auto` in the chroot); the wrappers then behave
  exactly like the real programs.
- In wifite's interface list `wlan0` is the third entry (after `p2p0` and
  `wifi-aware0`); only `wlan0` is usable.

## ABI compatibility

- Patch `0010` keeps struct members that exist only with optional subsystems
  out of the module-visible layout, and `.scmversion` pins the release string
  to the stock one. All 329 stock module symbol CRCs stay identical.
