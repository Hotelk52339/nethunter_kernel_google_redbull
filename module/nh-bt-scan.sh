#!/system/bin/sh
# nh-bt-scan v2.8: list the Bluetooth devices nearby (BLE and classic), about 20 seconds.
# The NetHunter button "BT: Scan Devices" runs it from /data/local/tmp.
CH=/data/local/nhsystem/kali-arm64
LIB=usr/local/lib/nh-internal-bt
MOD=/data/adb/modules/nh_internal_bt

pids_of() { pgrep -f "$1" 2>/dev/null; }

echo "=== Bluetooth scan ==="
if [ -z "$(pids_of nh-bt-attach)" ] || [ ! -e /sys/class/bluetooth/hci0 ]; then
  echo "X Kali Bluetooth is not running."
  echo "-> Press 'BT: Start Internal' first"
  exit 1
fi
[ -d $MOD ] && SRC=$MOD || SRC=/data/local/tmp
if [ ! -f $CH/$LIB/nh-bt-scan-inner.sh ] && [ -f $SRC/nh-bt-scan-inner.sh ]; then
  mkdir -p $CH/$LIB
  cp $SRC/nh-bt-scan-inner.sh $CH/$LIB/ && chmod 755 $CH/$LIB/nh-bt-scan-inner.sh
fi
mountpoint -q $CH/proc 2>/dev/null || mount --bind /proc $CH/proc 2>/dev/null
chroot $CH /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root sh /$LIB/nh-bt-scan-inner.sh ${1:-8}
