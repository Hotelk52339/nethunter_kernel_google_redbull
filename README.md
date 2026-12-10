# NetHunter Kernel for Pixel 4a 5G (bramble) — LineageOS 23.2

Custom Kali NetHunter kernel for the Google Pixel 4a 5G (`bramble`, SM7250) on
LineageOS 23.2 with working internal Wi-Fi monitor mode and frame injection,
internal Bluetooth from the Kali chroot, HID and the usual NetHunter options.
All stock vendor modules keep loading: the release string and the module-visible
symbol CRCs are identical to the stock kernel.

| Area | State (December 2026) |
|------|----------------------|
| Wi-Fi monitor mode (receive) | works on the internal WCN3998 |
| Wi-Fi frame injection | `aireplay-ng -9` 30/30 = 100% on the pinned channel |
| Monitor channel reporting | `iw` and aircrack-ng see the channel, no `--ignore-negative-one` needed |
| Wi-Fi driver at boot | loaded at ~5 s, no Wi-Fi framework errors |
| Internal Bluetooth (classic + BLE) from the Kali chroot | works, on-demand switch from Android Bluetooth |
| KeX desktop (TigerVNC + XFCE) | autostarts on `127.0.0.1:5901` |
| HID (USB Arsenal) | works with the panic-free `usbarsenal` of the module |
| External USB Wi-Fi / CAN / NFS / CIFS / containers | options enabled in the kernel; adapters not tested with hardware |

Details and numbers: [TEST-RESULTS.md](TEST-RESULTS.md).

## Requirements

- Google Pixel 4a 5G (`bramble`), unlocked bootloader, **LineageOS 23.2** whose
  stock kernel reports `4.19.325-cip136-st20-g2af5306961ae` (check with
  `adb shell uname -r` before flashing). The kernel was built from the
  LineageOS kernel tree commit `2af5306961ae`.
- Magisk.
- The NetHunter app with a Kali chroot (for the module's KeX and Bluetooth features).

Do not flash this kernel on a LineageOS build with a different kernel release
string (for example after an OTA update): its vendor modules would not load.

## Download

Release assets on the [releases page](../../releases):

| File | Purpose |
|------|---------|
| `Image` | the kernel, raw (`Image`), for `magiskboot` repacking — use this one |
| `Image.lz4-dtb` | the build output as it comes from the kernel tree (LZ4 frame with the DTB appended), for tools that expect `Image.lz4-dtb` |
| `nhbt-module-v2.5.zip` | Magisk module: patched Wi-Fi driver, KeX autostart, Bluetooth and HID helpers |
| `SHA256SUMS.txt` | checksums |

`Image.lz4-dtb` must not be copied over the `kernel` file of an unpacked boot
image: `magiskboot` expects the raw kernel there and would compress it twice.

## Installation

### 1. Kernel (keeps Magisk)

The kernel is put into the boot image that is currently on the phone, so Magisk
stays installed. The slot suffix below is the one `getprop ro.boot.slot_suffix`
prints (`_a` or `_b`).

```
adb push Image /sdcard/Download/
adb shell
su
cd /data/local/tmp && mkdir -p nhboot && cd nhboot
dd if=/dev/block/by-name/boot$(getprop ro.boot.slot_suffix) of=stock-boot.img
/data/adb/magisk/magiskboot unpack stock-boot.img
cp /sdcard/Download/Image kernel
/data/adb/magisk/magiskboot repack stock-boot.img
exit
exit
adb pull /data/local/tmp/nhboot/new-boot.img
adb pull /data/local/tmp/nhboot/stock-boot.img     # keep it: this is the rollback image
adb reboot bootloader
fastboot flash boot_b new-boot.img                  # boot_a or boot_b, see the slot suffix
fastboot reboot
```

After the reboot `uname -v` prints
`#17 SMP PREEMPT Thu Oct 15 02:49:01 CEST 2026` (`uname -r` is unchanged, as on
stock). Rollback at any time: `fastboot flash boot_b stock-boot.img`.

A LineageOS OTA update replaces the boot image; repeat this step afterwards.

### 2. Magisk module

Magisk app → Modules → Install from storage → `nhbt-module-v2.5.zip`, then
reboot. See [module/README.md](module/README.md) for what it does at boot.

## Usage

Wi-Fi monitor mode and injection (driver is loaded automatically at boot):

```
su
svc wifi disable                                      # keep the framework out of the way
ip link set wlan0 down
echo 4 > /sys/module/wlan/parameters/con_mode         # monitor mode
ip link set wlan0 up
airodump-ng -c <CH> wlan0                             # pin the channel first (Ctrl-C after a few seconds)
aireplay-ng -9 wlan0                                  # injection test: 30/30 = 100%
# back to normal Wi-Fi:
ip link set wlan0 down
echo 0 > /sys/module/wlan/parameters/con_mode
svc wifi enable
```

Injection only reaches access points on the pinned channel. Without pinning the
success rate drops to a few percent. The transmit encapsulation can be changed
with `echo 0|1|2|-1 > /sys/module/wlan/parameters/inj_encap_type` (0 = RAW,
default).

Bluetooth: NetHunter app buttons `BT: Start Internal`, `BT: Scan Devices`,
`BT: Status`, `BT: Stop (restore Android BT)`. Internal Kali Bluetooth and
Android Bluetooth are mutually exclusive (one shared chip), and the WCN3998
needs the module's keepalive daemon.

KeX: starts by itself after boot. From a computer:
`adb forward tcp:5901 tcp:5901`, then connect a VNC viewer to `127.0.0.1:5901`.

## How it works

- **Monitor mode receive** is the driver's own monitor mode
  (`con_mode=4`). The firmware drops management frames sent from a MONITOR vdev,
  so **injection** goes through a hidden STA vdev (`wlan_inj%d`) and the
  driver's management TX path; transmission is deferred to a workqueue. The
  stock monitor `netdev_ops` had no `.ndo_start_xmit`, which made raising the
  carrier panic. Notes: [docs/injection-port-CHANGES.md](docs/injection-port-CHANGES.md).
- **Channel reporting**: the driver had no way to query the monitor channel;
  patch `0012` adds the cfg80211 `.get_channel` op and a wext `SIOCGIWFREQ`
  handler.
- **Internal Bluetooth**: `hci_qca`/`btqca` patches let the WCN3998 be driven
  over its UART from the chroot.
- **ABI**: patch `0010` keeps struct members added by optional subsystems out of
  the module-visible layout, and `.scmversion` pins the release string to the
  stock one. The configuration adds 313 options to the stock one and removes none.
- **Driver at boot**: Magisk mounts module files only at the end of
  `post-fs-data`, after init has already loaded `/vendor/lib/modules/wlan.ko`.
  The module's `post-fs-data.sh` therefore loads or swaps the patched driver
  itself before the Wi-Fi framework starts.

## Building from source

```
git clone https://github.com/LineageOS/android_kernel_google_redbull -b lineage-23.2
cd android_kernel_google_redbull
git checkout 2af5306961ae
git am /path/to/patches/00*.patch                        # 0001 ... 0013 in order
cp /path/to/config/kernel.config out/.config             # mkdir out first, then olddefconfig
export PATH=/path/to/android/clang/r563880/bin:$PATH     # AOSP clang r563880
make O=out ARCH=arm64 CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy \
     OBJDUMP=llvm-objdump STRIP=llvm-strip CROSS_COMPILE=aarch64-linux-gnu- \
     CLANG_TRIPLE=aarch64-linux-gnu- olddefconfig dtbs Image.lz4-dtb
make <same flags> drivers/staging/qcacld-3.0/ modules     # wlan.ko
llvm-strip --strip-debug out/drivers/staging/qcacld-3.0/wlan.ko
```

The kernel release string stays `4.19.325-cip136-st20-g2af5306961ae`, so the
resulting `wlan.ko` loads on the stock LineageOS 23.2 kernel as well and the
stock modules load on this kernel.

## Repository layout

```
README.md, TEST-RESULTS.md, LICENSE
patches/     0001-0013 and a README describing each patch
config/      kernel.config of the shipped kernel
module/      Magisk module nh_internal_bt and the patched wlan.ko
docs/        injection-port-CHANGES.md, KALI-MR.md
```

## Known limitations and open points

- For LineageOS 23.2 with kernel release `4.19.325-cip136-st20-g2af5306961ae`
  only.
- Suspend/resume with the driver loaded from early boot was not formally tested
  (with the USB cable attached the phone does not suspend).
- The "another Wi-Fi driver is already loaded" case was exercised with an
  older build of the module on the same phone, not on a second phone.
- The NetHunter app itself switches SELinux to permissive at boot; the kernel
  configuration of this kernel is the stock one in that respect.
- The module never writes to `/vendor`. With Magisk modules disabled, the
  stock Wi-Fi driver is used.

## Credits

- [Loukious](https://github.com/Loukious) — qcacld-3.0 monitor-mode injection
  reference patch (hidden-vdev approach)
- [ex18a/qcacld-monitor-injection](https://github.com/ex18a/qcacld-monitor-injection) —
  verified injection architecture (SDM845/WCN3990)
- [kimocoder/qualcomm_android_monitor_mode](https://github.com/kimocoder/qualcomm_android_monitor_mode) —
  monitor mode via `con_mode`
- Kali NetHunter project, LineageOS

## License

Kernel and patches: GPL-2.0 (see [LICENSE](LICENSE)). `wlan.ko` is built from
the qcacld-3.0 and qca-wifi-host-cmn sources of the kernel tree (ISC/BSD-GPL
dual licence) and the patches in this repository.
