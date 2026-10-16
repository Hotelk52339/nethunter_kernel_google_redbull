#!/system/bin/sh
# nh-bt-scan: BLE + classic scan, human-friendly
BK=/data/data/com.offsec.nethunter/scripts/bootkali
echo "=== Bluetooth Scan ==="
STATE_OUT=$($BK custom_cmd 'sh /sdcard/Download/nh-bt-state.sh' 2>/dev/null | grep -aE "hci0|UP|DOWN|RUNNING|^[0-9]+$")
if ! echo "$STATE_OUT" | grep -q "UP RUNNING"; then
  echo "X Bluetooth is not running."
  echo "-> Press 'BT: Start Internal' first"
  exit 1
fi
if ! echo "$STATE_OUT" | grep -qE "^[0-9]+$"; then
  echo "(reviving keepalive...)"
  $BK custom_cmd 'sh /sdcard/Download/nh-bt-ka.sh' > /dev/null 2>&1
  sleep 2
fi
echo ""
$BK custom_cmd 'sh /sdcard/Download/nh-bt-scan-inner.sh' 2>/dev/null | grep -aE "DEV|---|:|name" | head -25
echo ""
echo "OK: Scan complete"
