#!/bin/sh
# nh_internal_bt: prepare the Kali chroot for KeX sessions. Runs at boot from service.sh.
#
# The KeX server is started by the NetHunter app itself: KeX Manager -> Start VNC, or at boot
# with the "Enable VNC at boot" checkbox. This script never starts a server.
export HOME=/root PATH=/usr/sbin:/usr/bin:/bin:/sbin

# Keep the screen visible for VNC users: no screensaver, no lock screen.
# xfconfd is not running while no session is up, so the channel file can be
# written directly; it is read when the session starts.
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

# Session helper, started by xfce4-session at the beginning of every KeX session, no matter how
# the server was started. Kali's /etc/X11/Xtigervnc-session does not use ~/.vnc/xstartup: it
# runs /etc/X11/Xsession and puts a "VNC config" window on the screen. The helper swaps that
# window for the invisible clipboard bridge (tigervncconfig -nowin), and it starts the system
# message bus when nobody did. The NetHunter app starts the bus before KeX when the server is
# started from the app; when KeX is started at boot nothing does, and without the bus
# xfce4-power-manager, polkit, udisks and friends fail with "Could not connect" and some
# desktop actions do not work.
mkdir -p /root/.config/autostart
cat > /root/.config/nhbt-kex-session.sh <<'EOF'
#!/bin/sh
if [ "$(id -u)" = 0 ] && ! pgrep -f "dbus-daemon --system" > /dev/null 2>&1; then
  rm -f /run/dbus/system_bus_socket /run/dbus/pid 2>/dev/null
  mkdir -p /run/dbus
  dbus-daemon --system --fork > /dev/null 2>&1
fi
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
