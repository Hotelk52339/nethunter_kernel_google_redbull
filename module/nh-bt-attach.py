#!/usr/bin/env python3
# nh-bt-attach: rfkill power cycle + open ttyHS0 + N_HCI ldisc + SETPROTO(QCA)
# WCN3998 on Pixel 4a 5G (bramble). Kernel must be nh-s2-bt13+
import os, fcntl, termios, time, struct, sys

rfk = '/sys/class/rfkill/rfkill0'
if open(rfk + '/type').read().strip() != 'bluetooth':
    for n in os.listdir('/sys/class/rfkill'):
        if open('/sys/class/rfkill/%s/type' % n).read().strip() == 'bluetooth':
            rfk = '/sys/class/rfkill/' + n

open(rfk + '/state', 'w').write('0\n')
time.sleep(0.5)
open(rfk + '/state', 'w').write('1\n')
time.sleep(0.5)
print("power: state=%s" % open(rfk + '/state').read().strip(), flush=True)

fd = os.open('/dev/ttyHS0', os.O_RDWR | os.O_NOCTTY)
a = termios.tcgetattr(fd)
a[0] = termios.IGNPAR; a[1] = 0; a[3] = 0
a[2] = termios.CS8 | termios.CLOCAL | termios.CREAD | termios.CRTSCTS
a[4] = termios.B115200; a[5] = termios.B115200
termios.tcsetattr(fd, termios.TCSANOW, a)

fcntl.ioctl(fd, termios.TIOCSETD, struct.pack('i', 15), True)
print("N_HCI ok", flush=True)
fcntl.ioctl(fd, 0x400455C8, 8)
print("SETPROTO ok - holding forever", flush=True)
n = 0
while True:
    time.sleep(10)
    n += 10
    print("alive %ds" % n, flush=True)
