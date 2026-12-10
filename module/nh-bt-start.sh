#!/system/bin/sh
# nh-bt-start v2.8: hand the internal Bluetooth controller over to the Kali chroot.
# The script waits for what it needs instead of sleeping for fixed times; a run takes about 15 s.
# The NetHunter button "BT: Start Internal" runs it from /data/local/tmp.
CH=/data/local/nhsystem/kali-arm64
LIB=usr/local/lib/nh-internal-bt
MOD=/data/adb/modules/nh_internal_bt
FW=/data/local/tmp/nhfw-overlay
LOG=/data/local/tmp/nh-bt-start.log
ALOG=/data/local/tmp/nh-bt-attach.log
HAL=vendor.bluetooth-1-0
# Kernels of release v2.8 and later keep the controller awake themselves while Kali uses it
# (the controller cannot be woken reliably once it has slept after an inquiry).
KA=/sys/module/hci_uart/parameters/keepalive
T0=$(date +%s)

say() { echo "[$(( $(date +%s) - T0 ))s] $*"; echo "$(date +%H:%M:%S) $*" >> $LOG; }
K() { chroot $CH /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root "$@"; }
pids_of() { pgrep -f "$1" 2>/dev/null; }
hci_present() { [ -e /sys/class/bluetooth/hci0 ] && echo 1 || echo 0; }
tty_holders() { ls -l /proc/[0-9]*/fd 2>/dev/null | grep -c ttyHS0; }
wait_free() { # $1 = number of quarter seconds, $2 = check that prints 0 when done
  n=0
  while [ $n -lt $1 ] && [ "$($2)" != "0" ]; do sleep 0.25; n=$((n+1)); done
  [ "$($2)" = "0" ]
}
deploy() {
  [ -d $MOD ] && SRC=$MOD || SRC=/data/local/tmp
  mkdir -p $CH/$LIB
  for f in nh-bt-attach.py nhbt-up.sh nh-bt-state.sh nh-bt-scan-inner.sh nh-bt-ka.sh bt-dos.sh; do
    if [ -f $SRC/$f ]; then cp $SRC/$f $CH/$LIB/$f && chmod 755 $CH/$LIB/$f; fi
  done
}
android_bt_on() {
  [ -w $KA ] && echo 0 > $KA
  settings put secure bluetooth_on 1
  [ "$(getprop init.svc.$HAL)" = running ] || start $HAL
  svc bluetooth enable >/dev/null 2>&1
}

echo "=== Kali Bluetooth: start ===" | tee $LOG
[ -x $CH/usr/bin/python3 ] || { say "X Kali chroot not found at $CH."; exit 1; }
[ -c /dev/ttyHS0 ] || { say "X /dev/ttyHS0 not found: this kernel has no driver for the Bluetooth UART."; exit 1; }
deploy

# Already running: nothing to do.
if [ -n "$(pids_of nh-bt-attach)" ] && K sh /$LIB/nh-bt-state.sh 2>/dev/null | grep -q "controller: answers"; then
  say "OK: Kali Bluetooth is already running."
  K sh /$LIB/nh-bt-state.sh 2>/dev/null
  exit 0
fi

say "[1/4] Releasing the controller from Android..."
# what is left of an earlier Kali session
for pat in nh-bt-attach ka-daemon bt-dos.sh; do
  for p in $(pids_of $pat); do kill -9 $p 2>/dev/null; done
done
wait_free 24 hci_present
svc bluetooth disable >/dev/null 2>&1
settings put secure bluetooth_on 0
if ! wait_free 24 tty_holders; then
  stop $HAL
  wait_free 24 tty_holders || android_bt_on
fi
if [ "$(tty_holders)" != "0" ]; then
  say "X Android Bluetooth still holds the controller. Switch Bluetooth off in the settings and press the button again."
  exit 1
fi

say "[2/4] Preparing firmware and chroot mounts..."
if [ ! -d $FW/qca ]; then
  mkdir -p $FW
  cp -a /vendor/firmware/. $FW/ 2>/dev/null
  mkdir -p $FW/qca
  cp /vendor/firmware/crbtfw32.tlv /vendor/firmware/crnv32.bin $FW/qca/ 2>/dev/null
fi
[ -f $FW/qca/crbtfw32.tlv ] || { say "X Firmware crbtfw32.tlv not found in /vendor/firmware."; android_bt_on; exit 1; }
mountpoint -q /vendor/firmware || mount --bind $FW /vendor/firmware
for m in dev proc sys; do
  mountpoint -q $CH/$m 2>/dev/null || mount --bind /$m $CH/$m 2>/dev/null
done
[ -c $CH/dev/ttyHS0 ] || { say "X $CH/dev is not mounted: /dev/ttyHS0 is not visible in the chroot."; android_bt_on; exit 1; }

say "[3/4] Loading the controller firmware..."
[ -w $KA ] && echo 1 > $KA
C0=$(dmesg | grep -c "QCA setup on UART is completed")
DONE=0
N=1
while [ $N -le 3 ] && [ $DONE = 0 ]; do
  setsid chroot $CH /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root /usr/bin/python3 /$LIB/nh-bt-attach.py > $ALOG 2>&1 < /dev/null &
  sleep 1
  DEAD=0
  i=0
  while [ $i -lt 100 ]; do
    if [ "$(dmesg | grep -c 'QCA setup on UART is completed')" -gt "$C0" ]; then DONE=1; break; fi
    if [ -z "$(pids_of nh-bt-attach)" ]; then DEAD=1; break; fi
    sleep 0.25
    i=$((i+1))
  done
  [ $DONE = 1 ] && break
  if [ $DEAD = 1 ]; then say "   attempt $N: $(tail -1 $ALOG 2>/dev/null | cut -c1-120)"; else say "   attempt $N: the controller did not finish its setup."; fi
  for p in $(pids_of nh-bt-attach); do kill -9 $p 2>/dev/null; done
  wait_free 24 hci_present
  N=$((N+1))
done
[ $DONE = 1 ] || { say "X The controller could not be started. Details: $ALOG"; android_bt_on; exit 1; }

say "[4/4] Bringing the interface up..."
ULOG=/data/local/tmp/nh-bt-up.log
N=1
while [ $N -le 2 ]; do
  K sh /$LIB/nhbt-up.sh > $ULOG 2>&1
  UPRC=$?
  cat $ULOG | tee -a $LOG
  [ $UPRC = 0 ] && break
  N=$((N+1))
done
if [ $UPRC != 0 ]; then
  for p in $(pids_of nh-bt-attach); do kill -9 $p 2>/dev/null; done
  say "X The controller did not finish starting (powered with LE on); it was given back to Android. Press the button again."
  android_bt_on
  exit 1
fi
K sh -c "service dbus start; service bluetooth start" >> $LOG 2>&1
R=$(K sh /$LIB/nh-bt-state.sh --selftest 2>/dev/null | tail -1)
if ! echo "$R" | grep -q passed; then
  # Kernels before release v2.8 need the old keep-alive of the chroot that keeps the controller awake.
  K sh /$LIB/nh-bt-ka.sh >> $LOG 2>&1
  R=$(K sh /$LIB/nh-bt-state.sh --selftest 2>/dev/null | tail -1)
fi
say "controller check: $R"
[ -n "$(pids_of ka-daemon)" ] && say "keep-alive: chroot process (older kernel)"
if ! echo "$R" | grep -q passed; then
  for p in $(pids_of nh-bt-attach); do kill -9 $p 2>/dev/null; done
  say "X The controller does not answer reliably; it was given back to Android. Press the button again. Details: $LOG"
  android_bt_on
  exit 1
fi
say "BlueZ: $(K sh -c 'service bluetooth status' 2>/dev/null | head -1 | sed 's/^\[ *[^]]*\] *//')"
say "OK: Kali Bluetooth is running."
echo "-> 'BT: Scan Devices' lists the devices nearby"
echo "-> the tools of the chroot (bluetoothctl, hcitool, btmgmt, ...) use hci0"
