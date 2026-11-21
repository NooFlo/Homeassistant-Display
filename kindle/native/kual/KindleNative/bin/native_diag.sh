#!/bin/sh
# native_diag.sh - KUAL: one-shot probes for the native kiosk.
#
# Appends a "native-diag" round to /mnt/us/kiosk/kiosk.log (readable over
# USB afterwards) and deliberately paints a text line on the screen: if
# the screen changes, fbink works; if not, the log says why.
#
# Safe at any time; touches nothing but /tmp scratch files.

KIOSK_DIR=/mnt/us/kiosk
L="$KIOSK_DIR/kiosk.log"

say() { echo "$(date '+%Y-%m-%d %H:%M:%S') native-diag: $*" >> "$L"; }
p() {
  say "-- $*"
  eval "$*" >/tmp/nd.out 2>&1
  RC=$?
  echo "$(date '+%Y-%m-%d %H:%M:%S') native-diag:    rc=$RC" >> "$L"
  # NOTE: plain head -n only - the 5.6.x busybox head predates `head -c`
  # (this exact trap silently blanked the first round's output).
  head -n 8 /tmp/nd.out | sed "s/^/$(date '+%Y-%m-%d %H:%M:%S') native-diag:    /" >> "$L"
}

. "$KIOSK_DIR/kiosk.env"

say "=== native diagnostics round (pid $$) ==="

p "uname -a"
p "date"

# The framework freeze target: is it lab126_gui on this firmware?
p "pidof lab126_gui"
p "pidof cvm"
p "ps w | grep -v grep | grep -e cvm -e gui | head -8"
p "ls /etc/upstart | grep -i -e gui -e lab126 | head"
p "initctl status lab126_gui"

# Framebuffer + input devices
p "cat /proc/fb"
p "ls /dev/fb* /dev/input/"
p "ls /sys/class/rtc/"

# Tools the loop depends on
p "which wget nc md5sum awk logger gasgauge-info"
p "ls -la /lib/ld-linux.so.3 /lib/libc.so.6"
p "ls -la $KIOSK_DIR/bin/"

# fbink binary
p '"$FBINK_BIN" -h 2>&1 | head -4'
p '"$FBINK_BIN" --version 2>&1 | head -2'

# THE screen tests: text print, then the exact operation the native
# loop performs. If "NATIVE DIAG OK" shows but the dashboard does not,
# the log below holds the fbink -i error (this is what round 1 lacked).
p '"$FBINK_BIN" "NATIVE DIAG OK"'
p '"$FBINK_BIN" -i "$KIOSK_DIR/dash.png"'
p '"$FBINK_BIN" -h 2>&1 | head -n 4'

# wait_tap: run with a 2s cap in the background so a wedged binary
# cannot hang the diagnostics (seen as a frozen KUAL, round abandoned).
( "$KIOSK_DIR/bin/wait_tap" "$TOUCH" 2 >/tmp/tap.out 2>&1; \
  echo "rc=$?" >/tmp/tap.rc ) &
TPID=$!
sleep 4
if kill -0 $TPID 2>/dev/null; then
  say "wait_tap: STILL RUNNING after 4s (wedged or a tap is missing)"
  kill -9 $TPID 2>/dev/null
  killall wait_tap 2>/dev/null
else
  say "wait_tap: $(cat /tmp/tap.rc 2>/dev/null) out: $(cat /tmp/tap.out 2>/dev/null | head -n 2)"
fi

# Server side, from the device's point of view
p 'wget -q -O /tmp/nd.png "http://$SERVER_IP:$SERVER_PORT/generated/dashboard.png" && ls -la /tmp/nd.png'
p 'wget -q -O - "http://$SERVER_IP:$SERVER_PORT/health" 2>&1 | head -2'

# Last native-loop syslog lines, if any survive the reboot
p "grep kiosk-native /var/log/messages 2>/dev/null | tail -20"

say "=== native diagnostics done ==="
exit 0
