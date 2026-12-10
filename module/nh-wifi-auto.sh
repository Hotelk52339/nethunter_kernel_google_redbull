#!/system/bin/sh
# nh_internal_bt: NetHunter button "WiFi auto (on/off)".
#
# Switches the automatic Wi-Fi handling of the airmon-ng / wifite wrappers in the chroot:
#   on  (default): Android Wi-Fi is switched off before monitor mode on the internal
#                  adapter and on again afterwards;
#   off          : the wrappers behave exactly like the real programs.
# The state is kept in /etc/nh_internal_bt/wifi-auto inside the chroot.
CH=/data/local/nhsystem/kali-arm64
F=$CH/etc/nh_internal_bt/wifi-auto
[ -d "$CH/usr" ] || { echo "Kali chroot not found: $CH"; exit 1; }
mkdir -p "${F%/*}"
if [ "$(cat "$F" 2>/dev/null)" = 0 ]; then
  echo 1 > "$F"; state=on
else
  echo 0 > "$F"; state=off
  # nothing is restored automatically any more: drop the memory of the current monitor session
  rm -f "$CH/run/nh_internal_bt/airmon-ng-wifi-was-on"
fi
echo "WiFi auto: $state"
echo "on  = Android Wi-Fi is switched off around monitor mode and on again afterwards"
echo "off = never; switch Wi-Fi off yourself before monitor mode"
