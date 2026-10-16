#!/system/bin/sh
# nh-bt-stop: clean return to Android BT (NO rfkill cycling - WiFi safe)
LOG=/data/local/tmp/nh-bt-stop.log
exec > $LOG 2>&1
echo "=== Stopping Kali BT, restoring Android BT ==="
for pid in $(ls /proc | grep -E '^[0-9]+$'); do
  cmd=$(cat /proc/$pid/cmdline 2>/dev/null | tr '\0' ' ')
  case "$cmd" in *nh-bt-attach*|*ka-daemon*|*bt-dos*) echo "kill $pid"; kill -9 $pid;; esac
done
sleep 3
umount /vendor/firmware 2>/dev/null
settings put secure bluetooth_on 1
svc bluetooth enable
sleep 4
start vendor.bluetooth-1-0 2>/dev/null
sleep 3
svc bluetooth enable
sleep 3
getprop init.svc.vendor.bluetooth-1-0
settings get secure bluetooth_on
dumpsys bluetooth_manager 2>/dev/null | grep -m1 -iE "state"
echo "=== done: Android BT should be ON ==="
