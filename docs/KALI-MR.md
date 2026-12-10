# Kali NetHunter kernel registry — merge request draft

Target repository: `gitlab.com/kalilinux/nethunter/build-scripts/kali-nethunter-kernels`
(branch `main`). What would be added: a second kernel `bramble-los` with
`android: sixteen` inside the existing `bramble` block of `devices.yml`, and the
image under `sixteen/bramble-los/Image.lz4-dtb`. The existing `bramble` entry
(stock Android 12L) stays untouched.

## Title

Add Pixel 4a 5G (bramble) kernel for LineageOS 23.2

## Description (draft)

Hi! This adds a NetHunter kernel for the Google Pixel 4a 5G (`bramble`, SM7250,
WCN3998) on LineageOS 23.2 (Android 16, kernel 4.19.325, LineageOS kernel tree
commit `2af5306961ae`).

### What works

- **WiFi monitor mode** on the internal chip (`con_mode=4`)
- **WiFi frame injection** on the internal chip through a hidden STA vdev —
  `aireplay-ng -9` 30/30 = 100% on the pinned channel (the firmware drops
  management frames sent from MONITOR vdevs)
- **Monitor channel reporting** (cfg80211 `get_channel` and `SIOCGIWFREQ`), so
  aircrack-ng works without `--ignore-negative-one`
- **Internal Bluetooth (classic + BLE) from the Kali chroot** (on-demand switch
  from Android Bluetooth; a keepalive daemon is required)
- **HID** (USB Arsenal), external USB WiFi drivers built in
- **ABI compatibility preserved**: release string and module-visible symbol
  CRCs identical to the stock kernel, all vendor modules keep loading

### Driver note

qcacld stays a loadable module. The patched `wlan.ko` (vermagic identical to
stock) is shipped separately in a Magisk module that loads or swaps it during
`post-fs-data`, because the registry installer does not overlay `/vendor` and
the `modules/` channel replaces the whole `/vendor/lib/modules` directory. The
module is at https://github.com/Hotelk52339/nethunter_kernel_google_redbull
(`module/`). Happy to provide the driver in whatever form the maintainers
prefer.

### Sources and validation

- Kernel sources (base commit, 13 patches, full config), `wlan.ko`, the Magisk
  module and the test results: https://github.com/Hotelk52339/nethunter_kernel_google_redbull
- Measured: injection 30/30, deauth floods (25,600 frames) and 30-minute soaks
  without panics, Wi-Fi framework start failures 0 in eight boots, KeX desktop
  autostart.

Happy to adapt the layout to whatever the build-scripts expect — feedback
welcome.
