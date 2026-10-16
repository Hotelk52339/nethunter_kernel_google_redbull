#!/bin/sh
# nh-bt-state: status check (chroot side)
hciconfig hci0
pgrep -f ka-daemon
