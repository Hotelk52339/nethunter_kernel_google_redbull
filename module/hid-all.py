#!/usr/bin/python3
# Nethunter HID language/launcher (chroot, package nethunter-utils).
# Fixed copy installed by the nh_internal_bt module:
#   - read_file() now reads every byte and ends at the end of the file (the old loop skipped the
#     first byte and never ended on Python 3, where b"" != "");
#   - the "reverse Windows 10" variant selects its own code path (it was unreachable);
#   - without a language option the US layout is used instead of stopping with an error.

import argparse
import sys
sys.path.append("/sdcard/nh_files/modules/")
from keyseed import *

parser = argparse.ArgumentParser(description='Nethunter HID language/launcher')
parser.add_argument('--us', help='Select US keyboard mapping', action='store_true')
parser.add_argument('--fr', help='Select FR keyboard mapping', action='store_true')
parser.add_argument('--de', help='Select DE keyboard mapping', action='store_true')
parser.add_argument('--es', help='Select ES keyboard mapping', action='store_true')
parser.add_argument('--sv', help='Select SV keyboard mapping', action='store_true')
parser.add_argument('--it', help='Select IT keyboard mapping', action='store_true')
parser.add_argument('--uk', help='Select UK keyboard mapping', action='store_true')
parser.add_argument('--ru', help='Select RU keyboard mapping', action='store_true')
parser.add_argument('--dk', help='Select DK keyboard mapping', action='store_true')
parser.add_argument('--no', help='Select NO keyboard mapping', action='store_true')
parser.add_argument('--pt', help='Select PT keyboard mapping', action='store_true')
parser.add_argument('--be', help='Select BE keyboard mapping', action='store_true')
parser.add_argument('--wincmd', '-w', help='Windows CMD', action='store_true')
parser.add_argument('--win7cmd', '-w7', help='Windows 7 CMD elevated', action='store_true')
parser.add_argument('--win8cmd','-w8', help='Windows 8 CMD elevated', action='store_true')
parser.add_argument('--win10cmd','-w10', help='Windows 10 CMD elevated', action='store_true')
parser.add_argument('--win_met','-win_met', help='Reverse Windows CMD', action='store_true')
parser.add_argument('--win10_met','-w10met', help='Reverse Windows 10 CMD', action='store_true')
parser.add_argument('--win8_met','-w8met', help='Reverse Windows 8 CMD', action='store_true')
parser.add_argument('--win7_met','-w7met', help='Reverse Windows 7 CMD', action='store_true')

args = parser.parse_args()

# LANGUAGE OPTIONS

if (args.us):
    locale='us'
elif (args.fr):
    locale='fr'
elif (args.de):
    locale='de'
elif (args.es):
    locale='es'
elif (args.sv):
    locale='sv'
elif (args.it):
    locale='it'
elif (args.uk):
    locale='uk'
elif (args.ru):
    locale='ru'
elif (args.dk):
    locale='dk'
elif (args.no):
    locale='no'
elif (args.pt):
    locale='pt'
elif (args.be):
    locale='be'
else:
    locale='us'

def read_file(filename):
    # every byte of the file, one after the other
    try:
        f = open(filename, "rb")
        for byte in f.read():
            findinlist(byte, locale)
    finally:
        f.close()

# HID Command Options
if (args.wincmd):
    wincmd(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/hid-cmd.conf")
elif (args.win7cmd):
    win7cmd_elevated(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/hid-cmd.conf")
elif (args.win8cmd):
    win8cmd_elevated(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/hid-cmd.conf")
elif (args.win10cmd):
    win10cmd_elevated(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/hid-cmd.conf")
elif (args.win_met):
    wincmd(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/rev-tcp")
elif (args.win7_met):
    win7cmd_elevated(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/rev-tcp")
elif (args.win8_met):
    win8cmd_elevated(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/rev-tcp")
elif (args.win10_met):
    win10cmd_elevated(locale)
    print("sleep 2")
    read_file(filename = "/sdcard/nh_files/configs/rev-tcp")

# All finished - Hit enter
enterb()
