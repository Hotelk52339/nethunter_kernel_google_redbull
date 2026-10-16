#!/bin/sh
# nh-bt-ka: keepalive daemon starter (chroot side)
# WCN3998 sleeps after ~100ms idle; wake is unreliable.
# This pings every 50ms keeping the chip awake 100%.
pkill -f ka-daemon 2>/dev/null
cat > /tmp/ka-daemon.sh << 'EOF'
#!/bin/sh
while true; do
  hcitool -i hci0 cmd 0x01 0x09 > /dev/null 2>&1
  sleep 0.05
done
EOF
chmod +x /tmp/ka-daemon.sh
setsid /tmp/ka-daemon.sh < /dev/null > /dev/null 2>&1 &
echo "keepalive started"
