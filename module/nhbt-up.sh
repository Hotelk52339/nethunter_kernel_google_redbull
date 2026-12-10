#!/bin/sh
# nhbt-up: bring hci0 up and power the controller on (chroot side). Polls instead of fixed sleeps.
PATH=/usr/sbin:/usr/bin:/sbin:/bin
# Every request to the controller is bounded: on kernels before release v2.8 a command can be
# lost while the controller sleeps, and a management command that waits for it would never return.
settings() { timeout 3 btmgmt info 2>/dev/null | sed -n 's/.*current settings: *//p'; }
ready() { echo "$1" | grep -qw powered && echo "$1" | grep -qw le; }

timeout 5 hciconfig hci0 up >/dev/null 2>&1
i=0
while [ $i -lt 40 ] && ! hciconfig hci0 2>/dev/null | grep -q "UP RUNNING"; do
  sleep 0.25; i=$((i+1))
done
hciconfig hci0 2>/dev/null | grep -q "UP RUNNING" || { echo "controller: hci0 did not come up"; exit 1; }

timeout 5 btmgmt power on >/dev/null 2>&1
i=0
while [ $i -lt 24 ]; do
  S=$(settings)
  echo "$S" | grep -qw powered && break
  sleep 0.25; i=$((i+1))
done
n=0
while ! ready "$S" && [ $n -lt 6 ]; do
  # The controller has to be powered with LE on, otherwise BLE scans are refused.
  # On kernels before release v2.8 a command only gets through after a pause of 2 s.
  sleep 2.2
  timeout 5 btmgmt le on >/dev/null 2>&1
  sleep 0.5
  S=$(settings)
  n=$((n+1))
done
echo "controller: ${S:-no answer from the management interface}"
ready "$S"
