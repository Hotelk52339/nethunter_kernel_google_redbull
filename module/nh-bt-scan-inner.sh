#!/bin/sh
# nh-bt-scan-inner: BLE and classic scan (chroot side), about SECS seconds per kind.
# Every discovery is stopped with a Stop Discovery of the same type before btmgmt exits, so
# the next scan always finds the controller ready (a killed btmgmt leaves "Busy" behind).
PATH=/usr/sbin:/usr/bin:/sbin:/bin
SECS=${1:-8}
case "$SECS" in ''|*[!0-9]*) SECS=8;; esac
[ "$SECS" -ge 3 ] && [ "$SECS" -le 60 ] || SECS=8

BLE=$(mktemp); CLS=$(mktemp)
cleanup() { timeout 3 btmgmt stop-find -l >/dev/null 2>&1; timeout 3 btmgmt stop-find -b >/dev/null 2>&1; rm -f $BLE $CLS; }
trap cleanup EXIT INT TERM HUP

scan() { # $1 = kind for btmgmt (-l or -b), $2 = seconds, $3 = output file; 0 when a discovery ran
  n=0
  while [ $n -lt 8 ]; do
    # stop what an interrupted scan of this kind left behind; the type of the stop request has to match
    timeout 3 btmgmt stop-find $1 >/dev/null 2>&1
    ( timeout $((SECS + 15)) stdbuf -oL btmgmt find $1 > $3 2>&1 ) &
    p=$!
    sleep 0.7
    if grep -q "discovering on" $3; then
      sleep $((SECS - 1))
      timeout 3 btmgmt stop-find $1 >/dev/null 2>&1
      wait $p 2>/dev/null
      return 0
    fi
    # not started: the controller is mostly still stopping a scan that was killed elsewhere
    wait $p 2>/dev/null
    n=$((n+1))
    [ $n -eq 4 ] && bluetoothctl --timeout 2 scan off >/dev/null 2>&1
    sleep 0.5
  done
  return 1
}

scan -l $SECS $BLE || { echo "X The BLE scan did not start: $(tail -1 $BLE)"; exit 1; }
scan -b $SECS $CLS || echo "(the classic inquiry did not run: $(tail -1 $CLS))"

# one line per device: kind address rssi address-type name
list() { # $1 = file, $2 = kind for its devices
  awk -v kind="$2" '
    /dev_found: / {
      addr = $3
      if (!(addr in best)) { order[++count] = addr; best[addr] = -999 }
      if ($8 + 0 > best[addr] + 0) best[addr] = $8
      type[addr] = (kind == "LE") ? $6 : "BR/EDR"
      next
    }
    /^name / && count { if (!(order[count] in name)) { sub(/^name /, ""); name[order[count]] = $0 } }
    END { for (i = 1; i <= count; i++) { a = order[i]; print kind, a, best[a], type[a], name[a] } }
  ' $1
}
LLE=$(list $BLE LE); LBR=$(list $CLS BR)

show() { # $1 = kind, $2 = title, $3 = list
  n=$(echo "$3" | grep -c "^$1 ")
  echo "--- $2: $n ---"
  [ "$n" = 0 ] && { echo "  (none found)"; return 0; }
  echo "$3" | grep "^$1 " | sort -k3,3nr | head -25 | while read -r k addr rssi atype rest; do
    if [ "$k" = LE ]; then extra=" ($atype)"; else extra=""; fi
    printf '  %s  %4s dBm%s  %s\n' "$addr" "$rssi" "$extra" "$rest"
  done
}
show LE "BLE devices" "$LLE"
show BR "Classic devices" "$LBR"
echo "OK: scan complete"
