#!/bin/sh
# nh-bt-scan-inner: BLE + classic scan (chroot side)
echo "--- BLE devices (12 sec) ---"
timeout 12 btmgmt find 2>/dev/null | grep -E "dev_found|name" | sed 's/.*dev_found: /DEV /' | head -20
echo ""
echo "--- Classic (10 sec) ---"
timeout 10 hcitool scan --length=8 2>/dev/null | tail -n +2
