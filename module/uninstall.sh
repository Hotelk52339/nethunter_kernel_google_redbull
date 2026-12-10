#!/system/bin/sh
# nh_internal_bt: run by Magisk when the module is removed.
#
# The wifite / airmon-ng wrappers and the "WiFi auto" switch were placed in the Kali chroot;
# take them out again so that the real programs are used afterwards. Everything else the
# module deployed (the safe usbarsenal, the app buttons, files inside the chroot) stays;
# see module/README.md.
CH=/data/local/nhsystem/kali-arm64
[ -d $CH/usr/local/sbin ] && rm -f $CH/usr/local/sbin/airmon-ng $CH/usr/local/sbin/wifite
rm -rf $CH/etc/nh_internal_bt
