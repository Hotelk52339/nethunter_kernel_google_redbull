#!/bin/sh
export PATH=/usr/sbin:/usr/bin:/bin:/sbin
# kill KA safely (pkill -f self-matches in sh -c; scan /proc instead)
for pid in $(ls /proc | grep -E '^[0-9]+$'); do
  cmd=$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null)
  case "$cmd" in *ka-daemon*) kill -9 $pid 2>/dev/null;; esac
done
sleep 1
# mgmt setup on an IDLE controller (KA spam makes mgmt ops return Busy)
hciconfig hci0 up
sleep 1
btmgmt power on
sleep 2
i=0
while [ $i -lt 4 ]; do
  btmgmt le on >/dev/null 2>&1
  sleep 2
  btmgmt info | grep "current settings" | grep -q " le" && break
  i=$((i+1))
done
btmgmt info | grep "current settings"
# keepalive only after mgmt setup
if [ -f /sdcard/Download/nh-bt-ka.sh ]; then
  sh /sdcard/Download/nh-bt-ka.sh
else
  sh /sdcard/Download/nhbt-ka-start.sh
fi
