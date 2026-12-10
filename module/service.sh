#!/system/bin/sh
# service.sh v2.7: idempotent boot setup (runs at every boot after boot_completed)
MODDIR=${0%/*}
LOG=/data/local/tmp/nh-bt-boot.log
echo "$(date) === service.sh v2.7 start ===" >> $LOG

# ============ 0. wait for boot + storage ============
N=0
while [ $N -lt 90 ]; do
  [ "$(getprop sys.boot_completed)" = "1" ] && break
  sleep 2; N=$((N+1))
done
sleep 20

# ============ 0b. Wi-Fi driver ============
# post-fs-data.sh normally loads the patched wlan.ko before the Wi-Fi framework
# starts. This block is the fallback for what it could not handle:
#   - nothing is loaded at all (e.g. the stock file in /vendor is broken)
#   - a stock or outdated driver is still loaded and must be swapped with Wi-Fi off
# The patched driver is recognised by its "inj_encap_type" module parameter.
# Like post-fs-data.sh, this only acts when the module fits the running kernel,
# and it puts the previous driver back if the patched one does not load.
MOD=/data/adb/modules/nh_internal_bt
KO=$MOD/system/vendor/lib/modules/wlan.ko
MARK=/sys/module/wlan/parameters/inj_encap_type
WLAN_KO=/vendor/lib/modules/wlan.ko
STOCK=$MOD/stock-wlan.ko
WLOG=/data/local/tmp/nhbt-boot.log
wlan_log() { echo "$(date) wlan: $*" >> $LOG; echo "$(date) wlan: $*" >> $WLOG; }
# vermagic of a module file, read from its .modinfo section (NUL-separated strings); the
# busybox modinfo applet that Magisk scripts get only accepts module names.
vermagic_of() { tr '\0' '\n' < "$1" 2>/dev/null | grep -m1 '^vermagic=' | cut -d= -f2- | cut -d' ' -f1; }
if [ -e "$MARK" ]; then
  wlan_log "patched driver already loaded"
else
  SRC=""
  [ -f "$KO" ] && SRC="$KO"
  [ -z "$SRC" ] && [ -f "$WLAN_KO" ] && SRC="$WLAN_KO"
  VM=""
  [ -n "$SRC" ] && VM=$(vermagic_of "$SRC")
  if [ -z "$SRC" ]; then
    wlan_log "no patched wlan.ko found"
  elif [ -z "$VM" ] || [ "$VM" != "$(uname -r)" ]; then
    wlan_log "wlan.ko was built for [$VM], this kernel is [$(uname -r)] - nothing to do"
  elif [ -d /sys/module/wlan ]; then
    # The original driver file, below the Magisk overlay, is the fallback if the
    # patched driver does not load. post-fs-data.sh keeps a copy; make one if missing.
    if [ ! -f "$STOCK" ]; then
      mkdir -p /dev/nhbt_vendor 2>/dev/null
      if mount -o bind /vendor /dev/nhbt_vendor 2>/dev/null; then
        cp /dev/nhbt_vendor/lib/modules/wlan.ko "$STOCK" 2>/dev/null || rm -f "$STOCK"
        umount /dev/nhbt_vendor 2>/dev/null
      fi
      rmdir /dev/nhbt_vendor 2>/dev/null
    fi
    WIFI_WAS_ON=$(settings get global wifi_on)
    wlan_log "another wlan driver is loaded - swapping it with Wi-Fi off"
    cmd wifi set-wifi-enabled disabled
    n=0
    while [ $n -lt 15 ] && dumpsys wifi 2>/dev/null | grep -m1 -q "Wi-Fi is enabled"; do
      sleep 1; n=$((n+1))
    done
    if timeout 8 rmmod wlan; then
      # let the kernel finish removing the sysfs entries of the old module
      n=0
      while [ -d /sys/module/wlan ] && [ $n -lt 20 ]; do sleep 0.1; n=$((n+1)); done
      timeout 15 insmod "$SRC" 2>>$LOG
      n=0
      while [ ! -e "$MARK" ] && [ $n -lt 20 ]; do sleep 0.1; n=$((n+1)); done
      if [ -e "$MARK" ]; then
        wlan_log "driver swapped: patched wlan.ko loaded"
      else
        wlan_log "driver swap: the patched wlan.ko did not load"
        [ -f "$STOCK" ] && insmod "$STOCK" 2>/dev/null && wlan_log "the previous wlan.ko was loaded again"
      fi
    else
      wlan_log "driver swap: rmmod failed, the previous driver stays loaded"
    fi
    [ "$WIFI_WAS_ON" = "1" ] && cmd wifi set-wifi-enabled enabled
  else
    if insmod "$SRC" 2>/data/local/tmp/nhbt-wlan-insmod.err; then
      wlan_log "insmod $SRC: OK"
    else
      wlan_log "insmod $SRC: FAILED rc=$? err=$(cat /data/local/tmp/nhbt-wlan-insmod.err 2>/dev/null)"
    fi
    sleep 2
  fi
  if [ -e "$MARK" ]; then
    wlan_log "verified: patched driver present (/sys/module/wlan/parameters/inj_encap_type)"
  else
    wlan_log "WARN: patched driver not active"
  fi
fi
# STA recovery: if the user had WiFi enabled but the framework gave up before
# the driver existed, re-enable so STA comes up after boot.
if [ -d /sys/module/wlan ] && [ "$(settings get global wifi_on 2>/dev/null)" = "1" ]; then
  if dumpsys wifi 2>/dev/null | head -5 | grep -q "Wi-Fi is disabled"; then
    wlan_log "wifi_on=1 but framework disabled -> svc wifi enable"
    svc wifi enable >> $LOG 2>&1
    wlan_log "svc wifi enable rc=$?"
  fi
fi

M=0
while [ $M -lt 40 ]; do
  ls /sdcard/Download > /dev/null 2>&1 && break
  sleep 3; M=$((M+1))
done
[ -f /data/local/tmp/nh-bt-OFF ] && echo "disabled by flag" >> $LOG && exit 0

# ============ 1. helpers to /sdcard (visible in chroot) ============
cp $MODDIR/nh-bt-attach.py /sdcard/Download/ 2>/dev/null
cp $MODDIR/nh-bt-ka.sh /sdcard/Download/ 2>/dev/null
cp $MODDIR/bt-dos.sh /sdcard/Download/ 2>/dev/null
cp $MODDIR/nh-bt-state.sh /sdcard/Download/ 2>/dev/null
cp $MODDIR/nh-bt-scan-inner.sh /sdcard/Download/ 2>/dev/null
echo "helpers deployed" >> $LOG

# ============ 2. safe usbarsenal (HID without kernel panic) ============
UA=/data/data/com.offsec.nethunter/scripts/usbarsenal
if [ -d /data/data/com.offsec.nethunter/scripts ] && [ -f $MODDIR/usbarsenal-safe.sh ]; then
  if ! head -3 $UA 2>/dev/null | grep -q "SAFE usbarsenal"; then
    cp $UA /data/local/tmp/usbarsenal.orig 2>/dev/null
    cp $MODDIR/usbarsenal-safe.sh $UA
    chown $(stat -c '%u:%g' /data/data/com.offsec.nethunter/scripts/bootkali 2>/dev/null) $UA 2>/dev/null
    chmod 755 $UA
    echo "usbarsenal replaced with SAFE version" >> $LOG
  fi
fi

# ============ 3. app buttons (English) ============
if [ -f /data/data/com.offsec.nethunter/databases/CustomCommandsFragment ]; then
  DB=/data/data/com.offsec.nethunter/databases/CustomCommandsFragment
  ADD() { # $1=label $2=command $3=env
    sqlite3 $DB "SELECT 1 FROM CustomCommandsFragment WHERE CommandLabel='$1';" 2>/dev/null | grep -q 1 && return
    sqlite3 $DB "INSERT INTO CustomCommandsFragment (id, CommandLabel, Command, RuntimeEnv, ExecutionMode, RunOnBoot) VALUES ((SELECT COALESCE(MAX(id),0)+1 FROM CustomCommandsFragment), '$1', '$2', '$3', 'interactive', 0);"
    echo "button added: $1" >> $LOG
  }
  ADD "BT: Start Internal"   "sh /data/local/tmp/nh-bt-start.sh" android
  ADD "BT: Scan Devices"     "sh /data/local/tmp/nh-bt-scan.sh" android
  ADD "BT: DoS Flood (input MAC)" "echo Enter MAC and press Enter:; read M; sh /sdcard/Download/bt-dos.sh \$M" kali
  ADD "BT: Status"           "sh /sdcard/Download/nh-bt-state.sh" kali
  ADD "BT: Stop (restore Android BT)" "sh /data/local/tmp/nh-bt-stop.sh" android
  ADD "WiFi auto (on/off)" "sh /data/local/tmp/nh-wifi-auto.sh && sleep 4 && exit" android
fi

# ============ 4. chroot (if it exists) ============
CH=/data/local/nhsystem/kali-arm64
if [ -d $CH/usr/bin ]; then
  if [ -f $CH/usr/bin/systemd-machine-id-setup ] && [ ! -f $CH/usr/bin/systemd-machine-id-setup.distrib ]; then
    chroot $CH /usr/bin/dpkg-divert --local --rename --add /usr/bin/systemd-machine-id-setup > /dev/null 2>&1
    printf '#!/bin/sh\nMID=$(cat /etc/machine-id 2>/dev/null | tr -d " \\n")\n[ ${#MID} -eq 32 ] && exit 0\nexec /usr/bin/systemd-machine-id-setup.distrib "$@"\n' > $CH/usr/bin/systemd-machine-id-setup
    chmod +x $CH/usr/bin/systemd-machine-id-setup
    echo "machine-id stub installed" >> $LOG
  fi
  if [ -f $MODDIR/xfce4-panel.xml ] && [ ! -f $CH/root/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml ]; then
    mkdir -p $CH/root/.config/xfce4/xfconf/xfce-perchannel-xml
    cp $MODDIR/xfce4-panel.xml $CH/root/.config/xfce4/xfconf/xfce-perchannel-xml/
    echo "xfce panel config installed" >> $LOG
  fi
  mountpoint -q $CH/dev 2>/dev/null || mount --bind /dev $CH/dev 2>/dev/null
  mountpoint -q $CH/proc 2>/dev/null || mount --bind /proc $CH/proc 2>/dev/null
  mountpoint -q $CH/sys 2>/dev/null || mount --bind /sys $CH/sys 2>/dev/null
  # KeX is started by the NetHunter app (KeX Manager -> Start VNC, or at boot with the
  # "Enable VNC at boot" checkbox). The module only prepares the chroot for the session.
  if [ -f $MODDIR/nhbt-kex-setup.sh ]; then
    chroot $CH /bin/sh < $MODDIR/nhbt-kex-setup.sh >> $LOG 2>&1 && echo "kex: chroot prepared" >> $LOG
  fi
  # wifite / airmon-ng: Android Wi-Fi is switched off before monitor mode on the internal
  # adapter and on again afterwards (nhbt-airmon-ng.sh, nhbt-wifite.sh). uninstall.sh removes them.
  mkdir -p $CH/usr/local/sbin
  if [ -f $MODDIR/nhbt-airmon-ng.sh ]; then
    cp $MODDIR/nhbt-airmon-ng.sh $CH/usr/local/sbin/airmon-ng && chmod 755 $CH/usr/local/sbin/airmon-ng && echo "airmon-ng wrapper installed" >> $LOG
  fi
  if [ -f $MODDIR/nhbt-wifite.sh ]; then
    cp $MODDIR/nhbt-wifite.sh $CH/usr/local/sbin/wifite && chmod 755 $CH/usr/local/sbin/wifite && echo "wifite wrapper installed" >> $LOG
  fi
fi

# ============ 5. launcher scripts to /data/local/tmp ============
cp $MODDIR/nh-bt-start.sh /data/local/tmp/ 2>/dev/null
cp $MODDIR/nh-bt-stop.sh /data/local/tmp/ 2>/dev/null
cp $MODDIR/nh-bt-scan.sh /data/local/tmp/ 2>/dev/null
cp $MODDIR/nh-wifi-auto.sh /data/local/tmp/ 2>/dev/null
chmod 755 /data/local/tmp/nh-bt-*.sh /data/local/tmp/nh-wifi-auto.sh 2>/dev/null

echo "$(date) === service.sh v2.7 done ===" >> $LOG
