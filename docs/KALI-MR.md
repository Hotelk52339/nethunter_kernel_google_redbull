# Kali NetHunter kernel MR — description (draft)

Target repo: `gitlab.com/kalilinux/nethunter/build-scripts/kali-nethunter-kernels`
Device: Google Pixel 4a 5G (`bramble`), kernel 4.19, LineageOS 23.2 base

## Title
Add Google Pixel 4a 5G (bramble) kernel — internal BT + WiFi monitor/injection

## Body (draft)

Hi! This adds a NetHunter kernel config/patch set for Google Pixel 4a 5G (`bramble`, SM7250, WCN3998) on LineageOS 23.2.

### What works
- **Internal Bluetooth (classic + BLE) from Kali chroot** on the stock WCN3998 chip (on-demand switch from Android BT; keepalive daemon required — chip sleeps after ~100 ms idle)
- **WiFi monitor mode (RX)** on the internal chip: `echo 4 > /sys/module/wlan/parameters/con_mode`
- **WiFi frame injection (TX)** on the internal chip via a hidden STA vdev — **30/30 = 100%** `aireplay-ng -9` success on channel-aligned tests (pin the channel first with `airodump-ng -c <CH>`; firmware discards mgmt TX from MONITOR vdevs, accepts AP/STA/IBSS/OCB only)
- **HID** (safe usbarsenal), standard NetHunter features
- **ABI compatibility preserved** — all stock vendor module CRCs unchanged (`#ifndef __GENKSYMS__` / KABI slots)

### Notable patches
1. `hci_qca`/`btqca`: WCN3998 support (version parser, NVM IBS bit, 3.2 Mbaud, VSE CC-ack, TLV timeout, HCI_RESET retry) — 8 patches
2. qcacld-3.0 injection (3 crash fixes + TX path):
   - `.ndo_start_xmit` for `wlan_mon_drv_ops` (stock monitor netdev has none — raising carrier panics with `CFI failure (target: (null))`)
   - mgmt TX deferred to a workqueue (calling it inline from `ndo_start_xmit` = softirq → `scheduling while atomic` → fatal exception)
   - NULL guard in `wma_mlme_vdev_notify_down_complete()` (DOWN_COMPLETE with NULL event data during hidden-vdev teardown)
   - hidden STA vdev via `hdd_open_adapter()`+`hdd_start_adapter()` (raw-WMI vdev-create crashes WCN3990-class firmware), TX via `wlan_mgmt_txrx_mgmt_frame_tx()` (real descriptor — avoids mgmt descriptor-pool leak; validated at ~57k frames)
   - bare-802.11 fallback in the monitor xmit parser (aireplay-ng sends frames without radiotap on FullMAC netdevs)

### Validation
- Stress: 10× `aireplay-ng -9` runs 100% success, 25,600-frame deauth floods, 30-minute soak — zero panics, no leaks
- Regression: STA round-trip (client connect + internet), `con_mode` 4↔0 switching ×4, module reload, Bluetooth — all clean

### Known limitations
- BT keepalive daemon required
- Internal Kali BT and Android BT mutually exclusive (shared chip, on-demand switch)
- FullMAC firmware limits mgmt-TX rate from hidden vdevs

### References
- Injection architecture: Loukious `android_kernel_xiaomi_sm8150@18c57c6`, `ex18a/qcacld-monitor-injection` (verified on SDM845/WCN3990)
- All patches are in the repo under `patches/`, English, apply cleanly to the LineageOS 23.2 bramble kernel tree

Happy to adapt the layout to whatever the build-scripts expect (defconfig naming, device dir structure) — feedback welcome.
