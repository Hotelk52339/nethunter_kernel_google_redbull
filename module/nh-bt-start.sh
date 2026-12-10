#!/system/bin/sh
# nh-bt-start: on-demand Kali BT bringup (default phone stays 100% stock)
BK=/data/data/com.offsec.nethunter/scripts/bootkali
FW=/data/local/tmp/nhfw-overlay
LOG=/data/local/tmp/nh-bt-start.log
echo "=== Starting internal Bluetooth ===" | tee $LOG

state() {
  STATE_OUT=$($BK custom_cmd 'sh /sdcard/Download/nh-bt-state.sh' 2>/dev/null | grep -aE "hci0|UP|DOWN|RUNNING|^[0-9]+$")
}

# FAST PATH: already running?
state
echo "$STATE_OUT" | grep -q "UP RUNNING" && echo "$STATE_OUT" | grep -qE "^[0-9]+$" && {
  echo "OK: Bluetooth is already running!"
  echo "-> Scan: 'BT: Scan Devices' button"
  exit 0
}

echo "[1/4] Stopping Android Bluetooth..."
svc bluetooth disable
settings put secure bluetooth_on 0
sleep 2
stop vendor.bluetooth-1-0 2>/dev/null
sleep 2
echo "      done"

echo "[2/4] Preparing firmware..."
if [ ! -d $FW/qca ]; then
  mkdir -p $FW
  cp -a /vendor/firmware/. $FW/ 2>/dev/null
  mkdir -p $FW/qca
  cp /vendor/firmware/crbtfw32.tlv $FW/qca/ 2>/dev/null
  cp /vendor/firmware/crnv32.bin $FW/qca/ 2>/dev/null
fi
mountpoint -q /vendor/firmware || mount --bind $FW /vendor/firmware
echo "      done"

echo "[3/4] Flashing chip (~60s, keep this open)..."
for pid in $(ls /proc | grep -E '^[0-9]+$'); do
  cmd=$(cat /proc/$pid/cmdline 2>/dev/null | tr '\0' ' ')
  case "$cmd" in *nh-bt-attach*|*ka-daemon*) kill -9 $pid;; esac
done
sleep 2
C0=$(dmesg | grep -c "QCA setup on UART is completed")
N=1
OK=0
while [ $N -le 3 ]; do
  echo "      attempt $N/3..."
  $BK custom_cmd 'setsid python3 /sdcard/Download/nh-bt-attach.py > /sdcard/nh-bt-out.log 2>&1 < /dev/null & echo BG' >> $LOG 2>&1 &
  BPID=$!
  kill $BPID 2>/dev/null
  sleep 45
  C1=$(dmesg | grep -c "QCA setup on UART is completed")
  if [ "$C1" -gt "$C0" ]; then OK=1; break; fi
  echo "      failed, retrying..."
  for pid in $(ls /proc | grep -E '^[0-9]+$'); do
    cmd=$(cat /proc/$pid/cmdline 2>/dev/null | tr '\0' ' ')
    case "$cmd" in *nh-bt-attach*) kill -9 $pid;; esac
  done
  sleep 2
  N=$((N+1))
done
if [ "$OK" = "1" ]; then
  echo "      done - chip flashed"
else
  echo "X Failed after 3 attempts. Press the button again."
  exit 1
fi

echo "[4/4] Bringing interface up + BlueZ (for Bluetooth Arsenal)..."
cp $MOD/nhbt-up.sh /sdcard/Download/ 2>/dev/null; chroot /data/local/nhsystem/kali-arm64 /usr/bin/env PATH=/usr/sbin:/usr/bin:/bin:/sbin sh /sdcard/Download/nhbt-up.sh >> $LOG 2>&1
sleep 1
UP_OK=0
M=1
while [ $M -le 4 ]; do
  $BK custom_cmd 'hciconfig hci0 up' >> $LOG 2>&1
  sleep 7
  state
  echo "$STATE_OUT" | grep -q "UP RUNNING" && { UP_OK=1; break; }
  M=$((M+1))
done
$BK custom_cmd 'service dbus start; service bluetooth start' >> $LOG 2>&1
if [ "$UP_OK" = "1" ]; then
  echo ""
  echo "=============================="
  echo "OK: Bluetooth is running!"
  echo "-> Scan: 'BT: Scan Devices'"
  echo "-> Attack: 'BT: DoS Flood'"
  echo "-> Bluetooth Arsenal: works"
  echo "=============================="
else
  echo "X Interface failed to start. Press the button again."
fi
