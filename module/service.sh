#!/system/bin/sh
# service.sh v2.1: Full auto-installer (idempotent, runs at every boot)
MODDIR=${0%/*}
LOG=/data/local/tmp/nh-bt-boot.log
echo "$(date) === service.sh v2.1 start ===" >> $LOG

# ============ 0. wait for boot + storage ============
N=0
while [ $N -lt 90 ]; do
  [ "$(getprop sys.boot_completed)" = "1" ] && break
  sleep 2; N=$((N+1))
done
sleep 20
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
  # remove old Russian buttons from previous versions
  sqlite3 $DB "DELETE FROM CustomCommandsFragment WHERE CommandLabel LIKE 'BT: Запуск%' OR CommandLabel LIKE 'BT: Скан%' OR CommandLabel LIKE 'BT: DoS AirPods%' OR CommandLabel LIKE 'BT: DoS по MAC%' OR CommandLabel LIKE 'BT: Статус%' OR CommandLabel LIKE 'BT: Стоп%';" 2>/dev/null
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
fi

# ============ 4. chroot fixes (if chroot exists) ============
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
  if [ -f $CH/root/.vnc/xstartup ] && [ ! -f $CH/root/.vnc/xstartup.bak ]; then
    cp $CH/root/.vnc/xstartup $CH/root/.vnc/xstartup.bak
    printf '#!/usr/bin/env sh\nset -e\nunset SESSION_MANAGER\nunset DBUS_SESSION_BUS_ADDRESS\nexport SHELL=/bin/bash\nstartxfce4 &\nXFCE_PID=$!\nsleep 8\npgrep -x xfce4-panel > /dev/null || DISPLAY=:1 xfce4-panel --replace &\nwait $XFCE_PID\n' > $CH/root/.vnc/xstartup
    chmod +x $CH/root/.vnc/xstartup
    echo "xstartup hardened" >> $LOG
  fi
fi

# ============ 5. launcher scripts to /data/local/tmp ============
cp $MODDIR/nh-bt-start.sh /data/local/tmp/ 2>/dev/null
cp $MODDIR/nh-bt-stop.sh /data/local/tmp/ 2>/dev/null
cp $MODDIR/nh-bt-scan.sh /data/local/tmp/ 2>/dev/null
chmod 755 /data/local/tmp/nh-bt-*.sh 2>/dev/null

echo "$(date) === service.sh v2.1 done ===" >> $LOG
