#!/bin/sh
# nh_internal_bt: airmon-ng wrapper for the internal Wi-Fi adapter (Qualcomm icnss / qcacld-3.0).
#
# Monitor mode on the internal chip is a driver-wide mode (con_mode): every interface of the
# chip disappears and is created anew. If Android's Wi-Fi is on at that moment, the framework
# loses its interface, records a "WifiNative Failure" and takes a bug report with a screenshot.
# Therefore, for the internal adapter only:
#   start : Android Wi-Fi is switched off first (when it was on), then the real airmon-ng runs;
#           if monitor mode does not come up, Android Wi-Fi is switched on again at once;
#   stop  : the real airmon-ng runs first, then Android Wi-Fi is switched on again as soon as
#           the chip is out of monitor mode and this wrapper switched it off earlier in this boot.
# Other adapters (USB) and every other airmon-ng call are passed through unchanged.
# Installed by service.sh as /usr/local/sbin/airmon-ng in the Kali chroot.

# The real airmon-ng: first one of that name in PATH that is not this script.
self=$(readlink -f "$0" 2>/dev/null); [ -n "$self" ] || self=$0
REAL=/usr/sbin/airmon-ng
oldifs=$IFS; IFS=:
for d in $PATH; do
  IFS=$oldifs
  [ -x "$d/airmon-ng" ] || continue
  [ "$(readlink -f "$d/airmon-ng" 2>/dev/null)" = "$self" ] && continue
  REAL=$d/airmon-ng; break
done
IFS=$oldifs
[ -x "$REAL" ] || { echo "airmon-ng (nh_internal_bt): real airmon-ng not found" >&2; exit 127; }

# "WiFi auto (on/off)" button of the NetHunter app: off = behave like the real airmon-ng.
[ "$(cat /etc/nh_internal_bt/wifi-auto 2>/dev/null)" = 0 ] && exec "$REAL" "$@"

# Android's own tools, used from inside the chroot.
android() {
  if [ -x /usr/bin/nsenter ]; then
    nsenter -t 1 -m -- /system/bin/sh -c "$1" 2>/dev/null
  else
    chroot /proc/1/root /system/bin/sh -c "$1" 2>/dev/null
  fi
}
[ "$(android 'echo ok')" = ok ] || android() { return 1; }
wifi_state() { android 'cmd wifi status 2>/dev/null | grep -m1 -o "Wifi is [a-z]*"' | awk '{print $3}'; }
# "wifi_on" is the user's setting: 1 when Wi-Fi is on.
wifi_wanted() { [ "$(android 'settings get global wifi_on')" = 1 ]; }
wifi_off() {
  android 'svc wifi disable' || return 1
  n=0
  while [ $n -lt 40 ]; do
    [ "$(wifi_state)" = disabled ] && ! pidof wpa_supplicant > /dev/null 2>&1 && return 0
    sleep 0.5; n=$((n+1))
  done
  return 1
}
wifi_on() { android 'svc wifi enable'; }

# Interface of the internal chip (the one whose monitor mode is driver-wide).
internal() {
  d=$(readlink -f "/sys/class/net/$1/device/driver" 2>/dev/null) || return 1
  case ${d##*/} in icnss|icnss2|cnss2|wlan) return 0 ;; esac
  return 1
}
monitor_on() { [ "$(cat /sys/class/net/wlan0/type 2>/dev/null)" = 803 ]; }

STATE=/run/nh_internal_bt/airmon-ng-wifi-was-on
BOOTID=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
handled=

case $1 in
  start|--enable)
    if [ -n "$2" ] && internal "$2" && [ -e /sys/module/wlan/parameters/con_mode ] && wifi_wanted; then
      handled=1
      mkdir -p "${STATE%/*}" && echo "$BOOTID" > "$STATE"
      if wifi_off; then
        echo "airmon-ng (nh_internal_bt): Android Wi-Fi switched off for monitor mode on the internal adapter; 'airmon-ng stop wlan0' switches it back on" >&2
      else
        rm -f "$STATE"; handled=
        echo "airmon-ng (nh_internal_bt): could not switch Android Wi-Fi off; the system may record a Wi-Fi failure" >&2
      fi
    fi
    ;;
esac

# Ctrl+C or a closed terminal reaches the real airmon-ng; this wrapper must survive to do its part afterwards.
trap : INT HUP TERM
"$REAL" "$@"; rc=$?

case $1 in
  start|--enable)
    if [ -n "$handled" ] && ! monitor_on; then
      rm -f "$STATE"
      wifi_on && echo "airmon-ng (nh_internal_bt): monitor mode did not come up, Android Wi-Fi switched on again" >&2
    fi
    ;;
  stop|--disable)
    if [ -f "$STATE" ] && [ "$(cat "$STATE" 2>/dev/null)" = "$BOOTID" ] && ! monitor_on; then
      rm -f "$STATE"
      wifi_on && echo "airmon-ng (nh_internal_bt): Android Wi-Fi switched on again" >&2
    fi
    ;;
esac
exit $rc
