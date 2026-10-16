# NetHunter Kernel for Pixel 4a 5G (bramble) — LineageOS 23.2

Custom NetHunter kernel for Google Pixel 4a 5G (`bramble`, SM7250) on LineageOS 23.2 with:

- **Internal Bluetooth (Kali)** — full classic + BLE from Kali chroot on the stock WCN3998 chip
- **HID attacks** — safe USB Arsenal (idempotent, panic-free)
- **WiFi monitor mode** — native RX on internal WCN3998 (`con_mode=4`)
- **WiFi frame injection** — TX on internal WCN3998 via hidden STA vdev (see status below)
- **ABI compatibility** — all 329 stock module CRCs preserved (`#ifndef __GENKSYMS__` / KABI slots); vendor modules load unchanged

## Device / software

| | |
|---|---|
| Device | Google Pixel 4a 5G (`bramble`) |
| SoC / WiFi+BT | Qualcomm SM7250 / WCN3998 (shared chip) |
| Base | LineageOS 23.2 (kernel 4.19.325) |
| Root | Magisk |
| Chroot | Kali NetHunter (nethunter-arm64) |

## Features in detail

### Internal Bluetooth (Kali)
Stock Android BT driver replaced at runtime on demand (phone stays stock after boot; a button switches the chip to Kali). Verified working: `l2ping`, SDP, inquiry (classic) and `btmgmt find` (BLE). DoS tested against real headphones.

8 kernel patches to `hci_qca`/`btqca`:
- `qca_soc_type` helper, serdev guard, WCN3998 version parser
- `vse_cc_fw` CC-ack handling, TLV 30s timeout, HCI_RESET retry
- NVM `data[0] |= 0x80` (IBS enable), `oper_speed` 3200000

**Mandatory keepalive daemon** (50 ms pings): the WCN3998 BT core sleeps after ~100 ms idle and the wake handshake is unreliable.

### WiFi monitor mode (RX)
```
echo 4 > /sys/module/wlan/parameters/con_mode
```
`airodump-ng` sees APs + clients; passive handshake capture works.

### WiFi frame injection (TX)
Implemented via a hidden STA-type vdev (`wlan_inj%d`) created with the driver's own adapter API — the WCN3998 firmware discards mgmt TX from MONITOR-type vdevs (accepts AP/STA/IBSS/OCB only). Frames are queued from `ndo_start_xmit` to a workqueue (process context) and submitted through `wlan_mgmt_txrx_mgmt_frame_tx()` (real mgmt descriptor — no DMA nbuf leaks).

The monitor netdev's `wlan_mon_drv_ops` in stock qcacld-3.0 has **no `.ndo_start_xmit`** — simply raising carrier on the monitor iface panics the kernel (NULL call, `CFI failure (target: (null))`). This kernel adds the missing handler. Details in `injection-port-CHANGES.md`.

Measured with `aireplay-ng -9`: **30/30 = 100%** injection success (probes answered by real APs) on channel-aligned tests. Stress-validated: 25,600-frame deauth floods and 30-minute soaks with zero panics and no descriptor leaks. See `TEST-RESULTS.md`.

**Important: pin the AP's channel first** (`airodump-ng -c <CH> wlan0`, a few seconds, then ^C) — injection only works on the target's channel. Without it the success rate drops to ~9%.

### HID
Safe `usbarsenal` (v3): idempotent, retry logic, no kernel panic on repeat runs.

## Building

```bash
# toolchain: AOSP clang r563880
make O=out ARCH=arm64 CC=clang LD=ld.lld \
  AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy OBJDUMP=llvm-objdump STRIP=llvm-strip \
  CROSS_COMPILE=aarch64-linux-gnu- CLANG_TRIPLE=aarch64-linux-gnu- \
  -j$(nproc)
```

## Installation

1. Flash the kernel boot image: `fastboot flash boot_b <nethunter-boot.img>`
   - Rollback anytime: `fastboot flash boot_b rollback-magisk-boot.img`
2. Flash the Magisk module (`nh_internal_bt`) and reboot.

## Usage

```bash
# WiFi monitor mode + injection (internal chip)
su
svc wifi enable                                   # loads firmware; wait ~25s
insmod /vendor/lib/modules/wlan.ko                # needed after reboot (not auto-loaded)
ip link set wlan0 down
echo 4 > /sys/module/wlan/parameters/con_mode     # monitor mode
ip link set wlan0 up

# PIN THE CHANNEL FIRST (required for injection to work!)
airodump-ng -c <CH> wlan0                         # a few seconds, then ^C

aireplay-ng -9 wlan0                              # injection test: expect 30/30 = 100%
aireplay-ng -0 100 -a <AP_MAC> wlan0              # deauth burst works too

# return to normal WiFi
ip link set wlan0 down
echo 0 > /sys/module/wlan/parameters/con_mode
svc wifi enable
```

Optional TX encap knob: `echo 0|1|2|-1 > /sys/module/wlan/parameters/inj_encap_type` (0=RAW default, 1=Native, 2=Ethernet, -1=fw default; re-applies on next frame batch).

Bluetooth (Kali chroot): use the NetHunter app buttons — `BT: Start Internal`, `Scan Devices`, `DoS Flood`, `Status`, `Stop` (restores Android BT).

## Known limitations

- WCN3998 BT core needs the keepalive daemon; without it, connections drop after ~100 ms idle.
- WiFi/BT share one chip — internal Kali BT and Android BT are mutually exclusive (switch via app buttons).
- FullMAC firmware limits mgmt-TX throughput from hidden vdevs; injection success rate is tool/firmware dependent.

## Credits

- [Loukious](https://github.com/Loukious) — qcacld-3.0 monitor-mode injection research and reference patches (android_kernel_xiaomi_sm8150 @ `18c57c6`)
- [ex18a/qcacld-monitor-injection](https://github.com/ex18a/qcacld-monitor-injection) — verified hidden-vdev injection architecture (SDM845/WCN3990)
- Kali NetHunter project

## License

Kernel: GPL-2.0. Patch files under `patches/` are provided under the same license as the upstream sources they modify.
