#!/system/bin/sh
# SAFE usbarsenal v4 — idempotent + retry bind. Never removes functions.
# Fixes "works every other time": no pointless unbind/rebind when mode already active.
# HID is the second USB gadget (g2). The system gadget (g1, ADB) is left as it is and is bound
# again for "reset". Only HID and reset are handled here; "hid,adb" works as HID only, because
# the two gadgets cannot share the USB port and the system ADB function stays with g1.

G1=/config/usb_gadget/g1
G2=/config/usb_gadget/g2
UDC=a600000.dwc3
LOG=/data/local/tmp/usbarsenal-safe.log

. ${0%/*}/bootkali_log 2>/dev/null || bklog() { echo "$@"; }
. ${0%/*}/bootkali_env 2>/dev/null || true

log_msg() { echo "$(date +%H:%M:%S) $*" >> $LOG; }

get_active() {
  for g in g1 g2; do
    [ "$(cat /config/usb_gadget/$g/UDC 2>/dev/null)" = "$UDC" ] && echo "$g" && return
  done
}

create_g2() {
  [ -d $G2 ] && return
  mkdir $G2 2>/dev/null
  echo 0x18d1 > $G2/idVendor
  echo 0x4a4a > $G2/idProduct
  mkdir -p $G2/strings/0x409 2>/dev/null
  echo "NetHunter HID" > $G2/strings/0x409/product 2>/dev/null
  mkdir $G2/functions/hid.0 2>/dev/null
  echo 1 > $G2/functions/hid.0/protocol
  echo 1 > $G2/functions/hid.0/subclass
  echo 8 > $G2/functions/hid.0/report_length
  printf '\x05\x01\x09\x06\xa1\x01\x05\x07\x19\xe0\x29\xe7\x15\x00\x25\x01\x75\x01\x95\x08\x81\x02\x95\x01\x75\x08\x81\x03\x95\x05\x75\x01\x05\x08\x19\x01\x29\x05\x91\x02\x95\x01\x75\x03\x91\x03\x95\x06\x75\x08\x15\x00\x25\x65\x05\x07\x19\x00\x29\x65\x81\x00\xc0' > $G2/functions/hid.0/report_desc
  mkdir $G2/functions/hid.1 2>/dev/null
  echo 1 > $G2/functions/hid.1/protocol
  echo 2 > $G2/functions/hid.1/subclass
  echo 4 > $G2/functions/hid.1/report_length
  printf '\x05\x01\x09\x02\xa1\x01\x09\x01\xa1\x00\x05\x09\x19\x01\x29\x05\x15\x00\x25\x01\x75\x01\x95\x05\x81\x02\x95\x01\x75\x03\x81\x01\x05\x01\x09\x30\x09\x31\x09\x38\x15\x81\x25\x7f\x75\x08\x95\x03\x81\x06\xc0\xc0' > $G2/functions/hid.1/report_desc
  mkdir $G2/configs/b.1 2>/dev/null
  ln -s $G2/functions/hid.0 $G2/configs/b.1/hid.0 2>/dev/null
  ln -s $G2/functions/hid.1 $G2/configs/b.1/hid.1 2>/dev/null
}

# The device nodes exist only while the gadget is bound. The NetHunter app starts an attack only
# when /dev/hidg0 and /dev/hidg1 are both usable by every user (mode 666), so they are opened for
# everyone on every call. Anything else that occupies the name is replaced: an attack started while
# HID was off leaves a plain file /dev/hidg0 behind, and that would swallow every report afterwards.
make_hidg_nodes() {
  local g=$1 i=0 dev major minor
  for f in /config/usb_gadget/$g/functions/hid.*; do
    dev=$(cat $f/dev 2>/dev/null)
    if [ -n "$dev" ]; then
      major=$(echo $dev | cut -d: -f1)
      minor=$(echo $dev | cut -d: -f2)
      [ -c /dev/hidg$i ] || rm -f /dev/hidg$i
      [ -c /dev/hidg$i ] || mknod /dev/hidg$i c $major $minor
      chmod 666 /dev/hidg$i
    fi
    i=$((i+1))
  done
}

# Bind gadget $1 with retries (fights EBUSY race + HAL grabbing UDC)
bind_with_retry() {
  local target=$1 i=0
  while [ $i -lt 6 ]; do
    # if the OTHER gadget holds the UDC (HAL race), release it
    for g in g1 g2; do
      [ "$g" = "$target" ] && continue
      if [ "$(cat /config/usb_gadget/$g/UDC 2>/dev/null)" = "$UDC" ]; then
        echo "" > /config/usb_gadget/$g/UDC 2>/dev/null
        sleep 0.4
      fi
    done
    echo $UDC > /config/usb_gadget/$target/UDC 2>/dev/null
    sleep 0.6
    if [ "$(cat /config/usb_gadget/$target/UDC 2>/dev/null)" = "$UDC" ]; then
      return 0
    fi
    log_msg "bind $target attempt $((i+1)) failed (g1=$(cat $G1/UDC 2>/dev/null) g2=$(cat $G2/UDC 2>/dev/null))"
    i=$((i+1))
  done
  return 1
}

do_hid() {
  log_msg "HID requested"
  if [ "$(get_active)" = "g2" ]; then
    log_msg "already active, skip"
  else
    local active=$(get_active)
    [ -n "$active" ] && { echo "" > /config/usb_gadget/$active/UDC 2>/dev/null; sleep 0.5; }
    create_g2
    if bind_with_retry g2; then
      log_msg "HID OK"
    else
      bklog "[-] HID bind failed after 6 retries"
      log_msg "HID FAIL"
      return 1
    fi
    sleep 0.5
  fi
  make_hidg_nodes g2
  if [ -c /dev/hidg0 ] && [ -c /dev/hidg1 ]; then
    bklog "[+] HID active: /dev/hidg0 /dev/hidg1"
  else
    bklog "[!] /dev/hidg0 or /dev/hidg1 is missing: choose reset and then HID again"
    log_msg "HID nodes missing"
  fi
}

do_adb() {
  log_msg "stock requested"
  if [ "$(get_active)" = "g1" ]; then
    bklog "[+] Already normal USB — nothing to do"
    log_msg "already active, skip"
    return 0
  fi
  local active=$(get_active)
  [ "$active" = "g2" ] && { echo "" > $G2/UDC 2>/dev/null; sleep 0.5; }
  if bind_with_retry g1; then
    bklog "[+] Back to normal USB (ADB/MTP)"
    log_msg "stock OK"
  else
    bklog "[-] restore failed"
    log_msg "stock FAIL"
    return 1
  fi
}

# App format: -t OS -f FUNCTIONS
TARGET_FUNCS=""
while getopts "t:f:v:p:m:P:s:" OPTS; do
  case "$OPTS" in
    t) ;;
    f) TARGET_FUNCS="$OPTARG" ;;
    *) ;;
  esac
done

if [ -n "$TARGET_FUNCS" ]; then
  log_msg "called with -f $TARGET_FUNCS"
  if echo "$TARGET_FUNCS" | grep -q "hid"; then
    echo "$TARGET_FUNCS" | grep -q "adb" && bklog "[i] ADB together with HID is not possible on this device: 'adb tcpip 5555' keeps the connection over Wi-Fi"
    do_hid
    exit $?
  fi
  echo "$TARGET_FUNCS" | grep -q -E "mass_storage|rndis|ecm|ncm|acm|midi|audio|ptp|mtp" && bklog "[i] only HID and reset are supported by the safe script on this device: switching back to normal USB"
  do_adb
  exit $?
fi

case "$1" in
  hid)       do_hid ;;
  adb|reset) do_adb ;;
  off)       bklog "[!] off causes panic - use 'adb' or reboot" ;;
  *)         do_adb ;;
esac
