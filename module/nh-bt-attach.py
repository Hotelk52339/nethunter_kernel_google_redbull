#!/usr/bin/env python3
# nh-bt-attach: power-cycle the WCN3998, attach the kernel's hci_qca line discipline to ttyHS0
# and keep the tty open for as long as Kali uses the controller (Pixel 4a 5G, bramble).
import os, fcntl, termios, time, struct, sys


def fail(message):
    print("attach failed: " + message, flush=True)
    sys.exit(1)


def bluetooth_rfkill():
    base = '/sys/class/rfkill'
    try:
        names = sorted(os.listdir(base))
    except OSError:
        names = []
    for n in names:
        try:
            if open('%s/%s/type' % (base, n)).read().strip() == 'bluetooth':
                return '%s/%s' % (base, n)
        except OSError:
            pass
    fail('no Bluetooth rfkill device (kernel without the Bluetooth power driver?)')


def main():
    rfk = bluetooth_rfkill()

    # The controller is powered through rfkill: off and on again, so that it starts in a known state.
    open(rfk + '/state', 'w').write('0\n')
    time.sleep(0.5)
    open(rfk + '/state', 'w').write('1\n')
    time.sleep(0.5)
    print("power: state=%s" % open(rfk + '/state').read().strip(), flush=True)

    try:
        fd = os.open('/dev/ttyHS0', os.O_RDWR | os.O_NOCTTY)
    except OSError as e:
        fail('cannot open /dev/ttyHS0 (%s); is /dev mounted inside the chroot?' % e.strerror)

    a = termios.tcgetattr(fd)
    a[0] = termios.IGNPAR; a[1] = 0; a[3] = 0
    a[2] = termios.CS8 | termios.CLOCAL | termios.CREAD | termios.CRTSCTS
    a[4] = termios.B115200; a[5] = termios.B115200
    termios.tcsetattr(fd, termios.TCSANOW, a)

    try:
        fcntl.ioctl(fd, termios.TIOCSETD, struct.pack('i', 15), True)      # N_HCI
    except OSError as e:
        fail('cannot attach the line discipline (%s); Android Bluetooth may still be using the controller' % e.strerror)
    print("N_HCI ok", flush=True)

    try:
        fcntl.ioctl(fd, 0x400455C8, 8)                                      # HCIUARTSETPROTO, HCI_UART_QCA
    except OSError as e:
        fail('cannot start the QCA protocol (%s)' % e.strerror)
    print("SETPROTO ok - controller attached, holding the tty", flush=True)

    # The kernel loads the firmware and registers hci0 on its own; this process only keeps the tty open.
    while True:
        time.sleep(3600)


main()
