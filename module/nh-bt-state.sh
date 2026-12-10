#!/bin/sh
# nh-bt-state: status of the Bluetooth controller in the chroot.
#   nh-bt-state.sh             status for people
#   nh-bt-state.sh --selftest  checks that commands reach the controller after short pauses
PATH=/usr/sbin:/usr/bin:/sbin:/bin
answers() { timeout 3 hcitool -i hci0 cmd 0x04 0x01 2>/dev/null | grep -q "HCI Event" && echo OK || echo FAIL; }
info() { timeout 3 btmgmt info 2>/dev/null; }

if [ "$1" = "--selftest" ]; then
  hciconfig hci0 2>/dev/null | grep -q "UP RUNNING" || { echo "selftest FAILED (hci0 is not up)"; exit 1; }
  sleep 2.5                       # the first command has to wake the controller on its own
  r1=$(answers); sleep 0.3; r2=$(answers); sleep 0.5; r3=$(answers); sleep 0.15; r4=$(answers); sleep 0.8; r5=$(answers)
  R="$r1 $r2 $r3 $r4 $r5"
  if echo "$R" | grep -q FAIL; then echo "selftest FAILED ($R)"; exit 1; fi
  echo "selftest passed (5/5)"
  exit 0
fi

if hciconfig hci0 2>/dev/null | grep -q "UP RUNNING"; then
  if [ "$(answers)" = OK ]; then A="answers"; else A="does NOT answer"; fi
  echo "hci0: UP RUNNING, controller: $A"
  k=$(cat /sys/module/hci_uart/parameters/keepalive 2>/dev/null)
  [ -n "$k" ] && echo "driver keep-awake: $([ "$k" = 1 ] && echo on || echo off)"
  echo "settings: $(info | sed -n 's/.*current settings: *//p')"
  echo "address: $(hciconfig hci0 2>/dev/null | sed -n 's/.*BD *[Aa]ddress: *//p')"
  info | grep -q discovering && echo "scan: running"
else
  echo "hci0: not running (Kali Bluetooth is off)"
fi
echo "BlueZ: $(service bluetooth status 2>&1 | head -1 | sed 's/^\[ *[^]]*\] *//')"
