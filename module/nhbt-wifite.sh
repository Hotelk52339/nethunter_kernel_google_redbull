#!/bin/sh
# nh_internal_bt: wifite wrapper.
#
# wifite leaves the adapter in monitor mode when it exits. With the internal adapter that means
# Android Wi-Fi stays off (the airmon-ng wrapper of this module switched it off, see
# nhbt-airmon-ng.sh). If this wifite run switched the internal adapter into monitor mode, it is
# taken out again when wifite exits and Android Wi-Fi comes back. Monitor mode that was already on
# before wifite started, and every other adapter, are left alone.
# Installed by service.sh as /usr/local/sbin/wifite in the Kali chroot.

self=$(readlink -f "$0" 2>/dev/null); [ -n "$self" ] || self=$0
REAL=/usr/sbin/wifite
oldifs=$IFS; IFS=:
for d in $PATH; do
  IFS=$oldifs
  [ -x "$d/wifite" ] || continue
  [ "$(readlink -f "$d/wifite" 2>/dev/null)" = "$self" ] && continue
  REAL=$d/wifite; break
done
IFS=$oldifs
[ -x "$REAL" ] || { echo "wifite (nh_internal_bt): real wifite not found" >&2; exit 127; }

# "WiFi auto (on/off)" button of the NetHunter app: off = behave like the real wifite.
[ "$(cat /etc/nh_internal_bt/wifi-auto 2>/dev/null)" = 0 ] && exec "$REAL" "$@"

monitor_on() { [ "$(cat /sys/class/net/wlan0/type 2>/dev/null)" = 803 ]; }
STATE=/run/nh_internal_bt/airmon-ng-wifi-was-on
before=0; monitor_on && before=1

# Ctrl+C or a closed terminal reaches wifite; this wrapper must survive to do its part afterwards.
trap : INT HUP TERM
"$REAL" "$@"; rc=$?

if [ "$before" = 0 ] && [ -e /sys/module/wlan/parameters/con_mode ] && { monitor_on || [ -f "$STATE" ]; }; then
  echo "wifite (nh_internal_bt): leaving monitor mode on the internal adapter, Android Wi-Fi is switched on again" >&2
  airmon-ng stop wlan0 >&2
fi
exit $rc
