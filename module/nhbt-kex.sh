#!/bin/sh
# nh_internal_bt: start the KeX desktop (TigerVNC :1 + XFCE) with a clean environment.
#
# The environment of the caller must not leak into the chroot. Android sets
# TMPDIR=/data/local/tmp (plus ANDROID_* and BOOTCLASSPATH); that path does not
# exist inside the chroot, and XFCE then cannot create its temp files
# (xfce4-session ICE files, gdk-pixbuf/glycin loaders): the panel and the
# desktop never appear and a session can exit right after starting. The server
# is therefore started through env -i.
export HOME=/root PATH=/usr/sbin:/usr/bin:/bin:/sbin
pgrep -x Xtigervnc > /dev/null 2>&1 && { echo "kex already running"; exit 0; }
rm -f /tmp/.X1-lock /tmp/.X11-unix/X1 2>/dev/null

# Keep the screen visible for VNC users: no screensaver, no lock screen.
# xfconfd is not running at this point, so the channel file can be written
# directly; it is read when the session starts.
if ! pgrep -x xfconfd > /dev/null 2>&1; then
  mkdir -p /root/.config/xfce4/xfconf/xfce-perchannel-xml
  cat > /root/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-screensaver.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-screensaver" version="1.0">
  <property name="lock" type="empty">
    <property name="enabled" type="bool" value="false"/>
  </property>
  <property name="saver" type="empty">
    <property name="enabled" type="bool" value="false"/>
  </property>
</channel>
EOF
fi

# Session helper, started by xfce4-session. Kali's /etc/X11/Xtigervnc-session does
# not use ~/.vnc/xstartup: it runs /etc/X11/Xsession and puts a "VNC config"
# window on the screen. The helper swaps that window for the invisible
# clipboard bridge (tigervncconfig -nowin).
mkdir -p /root/.config/autostart
cat > /root/.config/nhbt-kex-session.sh <<'EOF'
#!/bin/sh
sleep 6
if pgrep -x tigervncconfig > /dev/null 2>&1; then
  pkill -x tigervncconfig
  tigervncconfig -nowin > /dev/null 2>&1 &
fi
EOF
chmod 755 /root/.config/nhbt-kex-session.sh
cat > /root/.config/autostart/nhbt-kex-session.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=KeX session helper (nh_internal_bt)
Comment=Keeps the VNC clipboard bridge without the VNC config window
Exec=/root/.config/nhbt-kex-session.sh
Terminal=false
NoDisplay=true
X-XFCE-Autostart-Override=true
EOF

# System message bus. The NetHunter app starts it before KeX ("service dbus start");
# without it xfce4-power-manager, polkit, udisks and friends fail with
# "Could not connect" and some desktop actions do not work.
if ! pgrep -f "dbus-daemon --system" > /dev/null 2>&1; then
  rm -f /run/dbus/system_bus_socket /run/dbus/pid 2>/dev/null
  mkdir -p /run/dbus
  dbus-daemon --system --fork > /dev/null 2>&1
fi

env -i HOME=/root USER=root LOGNAME=root SHELL=/bin/bash LANG=C.UTF-8 \
  PATH=/usr/sbin:/usr/bin:/bin:/sbin TMPDIR=/tmp \
  vncserver :1 -geometry 1280x720 -depth 24 > /tmp/kex-start.log 2>&1
tail -3 /tmp/kex-start.log
