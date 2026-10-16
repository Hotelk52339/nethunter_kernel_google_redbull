# Patches

Patch series for the NetHunter kernel for Google Pixel 4a 5G (`bramble`),
based on the LineageOS 23.2 kernel tree (`android_kernel_google_redbull`,
kernel 4.19.325). All patches were exported from the tested development tree
and verified to apply cleanly in series order (`git apply --check`); the
result of applying `0001`-`0009` is byte-identical to the tree the shipped
`wlan.ko` and kernel image were built from.

Apply in numeric order with `git am` (or `git apply`) on top of the stock
kernel tree. Patches `0001`-`0009` must be applied in order: `0005` builds on
`0004`, and `0007` builds on `0001`. `0010`/`0011` are independent of the
others and of each other.

## Bluetooth — `hci_qca` / `btqca` (WCN3998 on the shared WCN3998 radio)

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

## WiFi — qcacld-3.0 monitor-mode frame injection

| Patch | Contents |
|-------|----------|
| `0009-wifi-qcacld-3.0-monitor-mode-frame-injection.patch` | `ndo_start_xmit` for `wlan_mon_drv_ops`, workqueue-deferred TX (softirq-safe), hidden STA vdev (`wlan_inj%d`) via the driver's own adapter API, RAW TX encap (`inj_encap_type` module param), radiotap/bare-802.11 frame parser, monitor-open idempotency + carrier up, SSR/mode-change vdev handling, NULL guard in `wma_mlme_vdev_notify_down_complete()`, plus the new `core/wma/src/wma_frame_inject.c` and `core/wma/inc/wma_frame_inject.h` sources |

Everything compiled into the shipped `wlan.ko` is covered by this series;
exploratory sources that were never added to the build are deliberately not
part of it.

## ABI compatibility

| Patch | Contents |
|-------|----------|
| `0010-abi-compat-genksyms-hide-optional-subsystem-members.patch` | members that exist only when optional subsystems (CAN, nf_tables, IP_VS, DCCP, SysV IPC, POSIX mqueues) are enabled are moved to the end of their structs and hidden from genksyms; USB_MON and VLAN_8021Q use reserved KABI slots — module-visible layout/CRCs of the default config stay stock |
| `0011-abi-compat-accept-module-crc-mismatches.patch` | `check_version()` accepts (instead of rejecting) symbol CRC mismatches so stock vendor_boot modules load on the extended config |

License: same as the upstream sources each patch modifies (GPL-2.0).
