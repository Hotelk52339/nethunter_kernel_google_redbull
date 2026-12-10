# Patches

Patch series for the NetHunter kernel for Google Pixel 4a 5G (`bramble`), based
on the LineageOS 23.2 kernel tree
[`LineageOS/android_kernel_google_redbull`](https://github.com/LineageOS/android_kernel_google_redbull),
branch `lineage-23.2`, commit `2af5306961ae` (kernel 4.19.325).

Apply in numeric order on top of that commit with `git am` or `git apply`.
Applying `0001`–`0010`, `0012`, `0013` and `0014` reproduces the tree the
shipped kernel image and `wlan.ko` were built from for every file the series
touches (checked by applying the series to a clean checkout of the base commit
and comparing the files one by one; `0014` was checked against the tree of
build #24).

Dependencies inside the series: `0005` builds on `0004`, `0007` on `0001`,
`0014` builds on `0001`–`0008` (it changes the same `hci_qca.c`),
`0009` and `0012` both modify qcacld-3.0 and must be applied in that order.
`0010`, `0012` and `0013` do not depend on the others.

An earlier revision of this repository listed a patch that made the kernel
accept module CRC mismatches. It was never part of the tested kernel (the stock
CRCs are preserved by `0010`) and has been removed.

## Bluetooth — `hci_qca` / `btqca` (WCN3998)

| Patch | Contents |
|-------|----------|
| `0001-bt-hci_qca-add-qca-soc-type-helper.patch` | `qca_soc_type()` helper safe for line-discipline mode (no serdev device); converts all `btsoc_type` lookups |
| `0002-bt-hci_qca-guard-serdev-only-paths-for-ldisc-mode.patch` | serdev-only paths (`qca_wcn3990_init()` reopen, `qca_power_setup()` regulators) guarded for ldisc use |
| `0003-bt-btqca-parse-wcn3998-version-response.patch` | version-response parser accepting both the 15-byte WCN3998 `EDL_PATCH_VER_RES_EVT` and the 14-byte ROME `EDL_APP_VER_RES_EVT` layouts |
| `0004-bt-btqca-raise-tlv-download-timeout-to-30s.patch` | TLV firmware segment ack timeout raised to 30 s (slow UART wire time) |
| `0005-bt-btqca-accept-command-complete-ack-for-last-tlv-segment.patch` | `vse_cc_fw` flag: WCN3998 (crbtfw) acks the last TLV segment with Command Complete, not a vendor event |
| `0006-bt-btqca-retry-hci-reset-with-ibs-wake.patch` | `HCI_RESET` retried up to 4x after firmware download, with a raw IBS `WAKE_IND` (0xFD) byte before each attempt |
| `0007-bt-btqca-enable-in-band-sleep-in-wcn3998-nvm.patch` | WCN3998 NVM tag handling: enable IBS (`data[0] |= 0x80`), do not write baud into `data[2]`, keep deep sleep off |
| `0008-bt-hci_qca-set-oper-speed-to-3200000.patch` | `oper_speed` 3000000 -> 3200000 (WCN3998 NVM default baud) |
| `0014-bt-hci_qca-keep-wcn3998-responsive-after-pauses.patch` | the controller sleeps 100–150 ms after the last exchange and no longer wakes after a classic inquiry: `qca_enqueue()` wakes it before any packet that does not follow the previous one within 80 ms; a WAKE_IND every 50 ms keeps it awake while it is in use (module parameter `hci_uart.keepalive`, off by default); WAKE_ACK in the asleep state wakes the transmit side; receive side starts awake; debug log packets of the controller (ACL handle `0x0EDC`) go to the monitor sockets only |

## WiFi — qcacld-3.0 monitor mode

| Patch | Contents |
|-------|----------|
| `0009-wifi-qcacld-3.0-monitor-mode-frame-injection.patch` | frame injection from the monitor interface: `.ndo_start_xmit` for `wlan_mon_drv_ops` (the stock one has none, raising the carrier panics with a CFI failure), TX deferred to a workqueue, hidden STA vdev (`wlan_inj%d`) created with the driver's own adapter API (the firmware drops management frames from MONITOR vdevs), RAW TX encap (`inj_encap_type` module parameter), radiotap/bare-802.11 frame parser, NULL guard in `wma_mlme_vdev_notify_down_complete()`, plus the new `wma_frame_inject.c/.h` |
| `0012-monitor-channel-reporting.patch` | the monitor interface reports its channel: cfg80211 `.get_channel` op (nl80211, used by `iw`) and a wext `SIOCGIWFREQ` handler (used by aircrack-ng); removes the need for `--ignore-negative-one` |

Everything compiled into the shipped `wlan.ko` is covered by `0009` and `0012`.

## Build and ABI

| Patch | Contents |
|-------|----------|
| `0010-abi-compat-genksyms-hide-optional-subsystem-members.patch` | members that exist only when optional subsystems (CAN, nf_tables, IP_VS, DCCP, SysV IPC, POSIX mqueues) are enabled are moved to the end of their structs and hidden from genksyms; USB_MON and VLAN_8021Q use reserved KABI slots — module-visible layout and CRCs of the default configuration stay stock |
| `0013-nethunter-config-and-build-fixes.patch` | in-tree NetHunter config fragment (`nethunter/nethunter.config`), compile fixes for the drivers the fragment enables, `sunrpc/clnt.h` and `vlan_dev.c` fixes, `.scmversion` pinning the release string to the stock `4.19.325-cip136-st20-g2af5306961ae` |

The complete configuration of the shipped kernel is `config/kernel.config`.

License: same as the upstream sources each patch modifies (GPL-2.0).
