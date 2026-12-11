# NetHunter Kernel for Pixel 4a 5G (bramble) — LineageOS 23.2

Kali NetHunter kernel for the Google Pixel 4a 5G (`bramble`) on LineageOS 23.2
with working Wi-Fi monitor mode and frame injection on the internal chip,
internal Bluetooth from the Kali chroot and HID. The release string and the
module-visible symbol CRCs are identical to the stock kernel, so all stock
vendor modules keep loading.

| Area | State (December 2026) |
|------|----------------------|
| Wi-Fi monitor mode (receive) | works on the internal WCN3998 |
| Wi-Fi frame injection | `aireplay-ng -9` 30/30 = 100% on the pinned channel |
| Monitor channel reporting | `iw` and aircrack-ng see the channel, no `--ignore-negative-one` |
| Wi-Fi driver at boot | loaded at ~5 s, no Wi-Fi framework errors |
| Internal Bluetooth (classic + BLE) from the Kali chroot | works: start in about 10 s, every device in the scan with its own name and signal, the Bluetooth Arsenal of the app answers (v2.9) |
| `airmon-ng` / wifite on the internal chip | Android Wi-Fi is switched off before monitor mode and on again afterwards; the NetHunter button "WiFi auto (on/off)" switches this handling off |
| KeX desktop (TigerVNC + XFCE) | started from the NetHunter app (Start VNC, or "Enable VNC at boot") |
| HID (USB Arsenal and the HID attacks of the app) | works with the panic-free `usbarsenal` and the HID fixes of the module (v2.9) |
| External USB Wi-Fi, CAN, NFS, CIFS, containers | options enabled in the kernel; no adapters were tested |

Numbers: [TEST-RESULTS.md](TEST-RESULTS.md). Background: [docs/TECHNICAL-NOTES.md](docs/TECHNICAL-NOTES.md).

## Requirements

- Google Pixel 4a 5G, unlocked bootloader, LineageOS 23.2 whose stock kernel
  reports `4.19.325-cip136-st20-g2af5306961ae` (`adb shell uname -r`). The
  kernel was built from the LineageOS kernel tree commit `2af5306961ae`.
- Magisk.
- The NetHunter app with a Kali chroot, for the module's Bluetooth features, the KeX
  session preparation and the `airmon-ng`/wifite wrappers.

Do not flash this kernel on a build with a different kernel release string (for
example after an OTA update): its vendor modules would not load.

## Download

From the [releases page](../../releases):

| File | Purpose |
|------|---------|
| `Image` | the raw kernel, for the `magiskboot` installation below. Use this one. |
| `Image.lz4-dtb` | the build output (LZ4 frame with the DTB appended), for tools that expect this name |
| `nhbt-module-v2.9.zip` | Magisk module: patched Wi-Fi driver, `airmon-ng`/wifite wrappers, Bluetooth and HID helpers |
| `SHA256SUMS.txt` | checksums |

`Image.lz4-dtb` must not be copied over the `kernel` file of an unpacked boot
image: `magiskboot` expects the raw kernel there and would compress it twice.

## Installation

### 1. Kernel (keeps Magisk)

The kernel is put into the boot image that is currently on the phone.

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
fastboot flash boot_b new-boot.img                  # boot_a or boot_b: the slot from getprop ro.boot.slot_suffix
fastboot reboot
```

After the reboot `uname -v` prints
`#24 SMP PREEMPT Thu Dec 10 23:27:31 CET 2026`; `uname -r` is unchanged.
Rollback: `fastboot flash boot_b stock-boot.img`.

A LineageOS OTA update replaces the boot image; repeat this step afterwards.

### 2. Magisk module

Magisk app → Modules → Install from storage → `nhbt-module-v2.9.zip`, then
reboot. What the module does: [module/README.md](module/README.md).

The module also works with the kernel of the earlier releases (`#17`): the
Bluetooth start then takes about 20 s instead of 10 s, because the module has
to keep the controller awake itself.

## Usage

Wi-Fi monitor mode and injection (the driver is loaded at boot by the module). In
the NetHunter terminal `airmon-ng start wlan0` and `wifite` switch Android Wi-Fi
off before monitor mode and on again afterwards (wrappers of the module in
`/usr/local/sbin`); USB adapters are left to airmon-ng. The NetHunter button
"WiFi auto (on/off)" switches this handling off. Without it:

```
su
svc wifi disable                                      # otherwise Android records a Wi-Fi failure and takes a bug report
ip link set wlan0 down
echo 4 > /sys/module/wlan/parameters/con_mode         # monitor mode
ip link set wlan0 up
airodump-ng -c <CH> wlan0                             # pin the channel (Ctrl-C after a few seconds)
aireplay-ng -9 wlan0                                  # injection test: 30/30 = 100%
# back to normal Wi-Fi:
ip link set wlan0 down
echo 0 > /sys/module/wlan/parameters/con_mode
svc wifi enable
```

Injection only reaches access points on the pinned channel; without pinning the
success rate drops to a few percent.

Bluetooth: NetHunter app buttons `BT: Start Internal` (about 10 s),
`BT: Scan Devices` (about 15 s: BLE devices and classic devices),
`BT: Status`, `BT: Stop (restore Android BT)`. Kali Bluetooth and Android
Bluetooth exclude each other (one chip). The Bluetooth Arsenal and the other
tools of the chroot use `hci0` while Kali Bluetooth is running.

HID: USB Arsenal → set the USB interface to HID, then the HID attacks and
DuckHunter HID of the app. The keyboard layout chosen in the app has to be the
layout of the target computer. HID and ADB at the same time is not supported
by the safe `usbarsenal`; connect ADB over Wi-Fi (`adb tcpip 5555`) first.

KeX: NetHunter app → KeX Manager → Start VNC (or tick "Enable VNC at boot").
From a computer: `adb forward tcp:5901 tcp:5901`, then connect a VNC viewer to
`127.0.0.1:5901`.

## Building from source

```
git clone https://github.com/LineageOS/android_kernel_google_redbull -b lineage-23.2
cd android_kernel_google_redbull
git checkout 2af5306961ae
git am /path/to/patches/00*.patch                        # 0001 ... 0014 in order
mkdir -p out && cp /path/to/config/kernel.config out/.config
export PATH=/path/to/android/clang/r563880/bin:$PATH     # AOSP clang r563880
make O=out ARCH=arm64 CC=clang LD=ld.lld AR=llvm-ar NM=llvm-nm OBJCOPY=llvm-objcopy \
     OBJDUMP=llvm-objdump STRIP=llvm-strip CROSS_COMPILE=aarch64-linux-gnu- \
     CLANG_TRIPLE=aarch64-linux-gnu- olddefconfig dtbs Image.lz4-dtb
make <same flags> drivers/staging/qcacld-3.0/ modules     # wlan.ko
llvm-strip --strip-debug out/drivers/staging/qcacld-3.0/wlan.ko
```

## Known limitations

- For LineageOS 23.2 with kernel release `4.19.325-cip136-st20-g2af5306961ae` only.
- Suspend/resume with the driver loaded from early boot was not formally tested
  (with the USB cable attached the phone does not suspend).
- The "another Wi-Fi driver is already loaded" case was exercised with an older
  build of the module on the same phone, not on a second phone.
- The NetHunter app itself switches SELinux to permissive at boot; the kernel
  configuration is the stock one in that respect.
- The module never writes to `/vendor`. With Magisk modules disabled, the stock
  Wi-Fi driver is used.
- wifite's PMKID step needs fake authentication, which the test access point
  refused; capturing the handshake through deauthentication works.
- When monitor mode was started through the wrappers but ended another way (for
  example `echo 0 > /sys/module/wlan/parameters/con_mode` or a reboot), Android
  Wi-Fi is switched on again in Android's settings.
- Classic device discovery was verified on the earlier kernel build with a TV
  in range; during the tests of build `#24` no classic-discoverable device was
  nearby (the inquiry ran and completed).
- BadBT, CarWhisperer and rfcomm of the Bluetooth Arsenal need a second
  Bluetooth device and were not tested.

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
dual licence) and the patches in this repository. `hid-keyboard-arm64` and
`keyseed.py` come from the Kali NetHunter app (GPL-2.0); `hid-all.py` is the
`nethunter-utils` script of Kali with the fixes described in
[module/README.md](module/README.md).
