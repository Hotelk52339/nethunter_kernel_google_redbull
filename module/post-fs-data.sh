#!/system/bin/sh
# nh_internal_bt - post-fs-data stage (runs once per boot, before the Wi-Fi framework starts).
#
# Make the patched Wi-Fi driver the one that is loaded at boot.
#
# Why this has to happen here: init loads /vendor/lib/modules/wlan.ko with its own
# insmod pass ("insmod_sh", 3-5 s after boot). Magisk mounts the files of a module
# only at the END of post-fs-data, and the Wi-Fi HAL starts right after this stage,
# so this is the last moment at which the driver can be replaced without the Wi-Fi
# framework noticing. The module file is therefore taken straight from the module
# directory.
#
# The patched driver is recognised by its "inj_encap_type" module parameter,
# which the stock qcacld driver does not have.
#
# Safety: the driver is only replaced when the module fits the running kernel
# (identical vermagic), and the driver that was loaded before is put back if the
# patched one does not load, so Wi-Fi keeps working after a ROM update that
# changes the kernel.
MODDIR=${0%/*}
LOG=/data/local/tmp/nhbt-early.log
KO="$MODDIR/system/vendor/lib/modules/wlan.ko"
MARK=/sys/module/wlan/parameters/inj_encap_type
STOCK="$MODDIR/stock-wlan.ko"

log() { echo "$(cut -d. -f1 /proc/uptime)s post-fs-data: $*" >> "$LOG"; }

# vermagic of a module file, read from its .modinfo section (NUL-separated strings).
# modinfo is not used on purpose: the busybox applet that Magisk scripts get only
# accepts module names.
vermagic_of() { tr '\0' '\n' < "$1" 2>/dev/null | grep -m1 '^vermagic=' | cut -d= -f2- | cut -d' ' -f1; }

echo "=== $(date) post-fs-data ===" >> "$LOG"
[ -f "$KO" ] || { log "no wlan.ko in the module directory, nothing to do"; exit 0; }

# Let init finish its own insmod pass first (the stock wlan.ko is its last entry).
n=0
while [ "$(getprop init.svc.insmod_sh)" = "running" ] && [ $n -lt 12 ]; do
  sleep 0.5
  n=$((n+1))
done

[ -e "$MARK" ] && { log "patched driver already loaded"; exit 0; }

# Only replace the driver when the module was built for this kernel.
VM=$(vermagic_of "$KO")
if [ -z "$VM" ] || [ "$VM" != "$(uname -r)" ]; then
  log "wlan.ko was built for [$VM], this kernel is [$(uname -r)] - leaving the loaded driver alone"
  exit 0
fi

if [ -d /sys/module/wlan ]; then
  # Keep the driver that is loaded now, so it can be put back if the patched one fails.
  # At this point Magisk has not mounted the module yet, so this is the original file.
  cp /vendor/lib/modules/wlan.ko "$STOCK" 2>/dev/null || rm -f "$STOCK"
  if timeout 6 rmmod wlan >> "$LOG" 2>&1; then
    log "unloaded the previously loaded wlan.ko"
  else
    log "rmmod wlan failed - left as is (service.sh retries with Wi-Fi off)"
    exit 0
  fi
  # let the kernel finish removing the sysfs entries of the old module
  n=0
  while [ -d /sys/module/wlan ] && [ $n -lt 20 ]; do
    sleep 0.1
    n=$((n+1))
  done
fi

timeout 10 insmod "$KO" >> "$LOG" 2>&1
# The marker parameter is the proof that the patched driver is active; give it a moment.
n=0
while [ ! -e "$MARK" ] && [ $n -lt 20 ]; do
  sleep 0.1
  n=$((n+1))
done
if [ -e "$MARK" ]; then
  log "patched wlan.ko loaded"
else
  log "insmod of the patched wlan.ko failed"
  # Put the previous driver back so Wi-Fi keeps working.
  for f in "$STOCK" /vendor/lib/modules/wlan.ko; do
    [ -f "$f" ] || continue
    if timeout 10 insmod "$f" >> "$LOG" 2>&1; then
      log "the previous wlan.ko was loaded again"
      break
    fi
  done
fi
exit 0
