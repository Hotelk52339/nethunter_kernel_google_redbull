#!/system/bin/sh
# nh-bt-stop v2.8: give the internal Bluetooth controller back to Android.
# The NetHunter button "BT: Stop (restore Android BT)" runs it from /data/local/tmp.
CH=/data/local/nhsystem/kali-arm64
LOG=/data/local/tmp/nh-bt-stop.log
HAL=vendor.bluetooth-1-0
T0=$(date +%s)

say() { echo "[$(( $(date +%s) - T0 ))s] $*"; echo "$(date +%H:%M:%S) $*" >> $LOG; }
pids_of() { pgrep -f "$1" 2>/dev/null; }
hci_present() { [ -e /sys/class/bluetooth/hci0 ] && echo 1 || echo 0; }
bt_state() { dumpsys bluetooth_manager 2>/dev/null | grep -m1 -i "state" | tr -s ' \n' ' '; }

echo "=== Kali Bluetooth: stop ===" | tee $LOG
for pat in nh-bt-attach ka-daemon bt-dos.sh; do
  for p in $(pids_of $pat); do kill -9 $p 2>/dev/null; done
done
n=0
while [ $n -lt 24 ] && [ "$(hci_present)" = 1 ]; do sleep 0.25; n=$((n+1)); done
# the kernel keep-awake of the controller is only meant for the Kali session
KA=/sys/module/hci_uart/parameters/keepalive
[ -w $KA ] && echo 0 > $KA
mountpoint -q /vendor/firmware && umount /vendor/firmware 2>/dev/null
say "[1/2] Kali Bluetooth stopped"

say "[2/2] Switching Android Bluetooth on..."
settings put secure bluetooth_on 1
[ "$(getprop init.svc.$HAL)" = running ] || start $HAL
svc bluetooth enable >/dev/null 2>&1
n=0
while [ $n -lt 120 ]; do
  S=$(bt_state)
  echo "$S" | grep -q -i -E "state: on|enabled: true|is on" && break
  [ $((n % 16)) -eq 15 ] && svc bluetooth enable >/dev/null 2>&1
  sleep 0.25
  n=$((n+1))
done
say "Android Bluetooth: ${S:-state unknown}"
if [ $n -lt 120 ]; then
  say "OK: Android Bluetooth is on again."
else
  say "X Android Bluetooth did not come on by itself. Toggle Bluetooth in the settings."
  exit 1
fi
