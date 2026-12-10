#!/bin/sh
# nh-bt-ka: keepalive daemon starter (chroot side)
# WCN3998 sleeps after ~100ms idle; wake is unreliable.
# Pings every 50ms keeping the chip awake. No setsid dependency.
export PATH=/usr/sbin:/usr/bin:/bin:/sbin
pkill -f ka-daemon 2>/dev/null
cat > /tmp/ka-daemon.sh << 'EOF'
#!/bin/sh
export PATH=/usr/sbin:/usr/bin:/bin:/sbin
while true; do
  hcitool -i hci0 cmd 0x01 0x09 > /dev/null 2>&1
  sleep 0.05
done
EOF
chmod +x /tmp/ka-daemon.sh
( /tmp/ka-daemon.sh >/dev/null 2>&1 & )
sleep 1
pgrep -f ka-daemon >/dev/null && echo "keepalive started (pid $(pgrep -f ka-daemon))" || echo "keepalive FAILED to start"
