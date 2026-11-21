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

# Framework/wakeup watchdog state and input stack (grab visibility)
p "initctl status lab126_gui"
p "initctl status lab126_gui_monitor"
p "cat /proc/bus/input/devices 2>/dev/null | head -n 14"

# Tools the loop depends on
p "which wget nc md5sum awk logger gasgauge-info"
p "ls -la /lib/ld-linux.so.3 /lib/libc.so.6"
p "ls -la $KIOSK_DIR/bin/"

# fbink binary
p '"$FBINK_BIN" -h 2>&1 | head -4'
p '"$FBINK_BIN" --version 2>&1 | head -2'

# THE screen tests: stock eips image draw first (the PW1's only working
# image path), then the exact fbink operation for comparison.
p '"$FBINK_BIN" "NATIVE DIAG OK"'
p 'ls -la $(which eips) 2>/dev/null'
p 'eips -g "$KIOSK_DIR/dash.png"'
p '"$FBINK_BIN" -i "$KIOSK_DIR/dash.png"'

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

# Touch calibration: prompt on screen, then capture two reference taps
# (top-left, top-right corners). Raw evdev + the effective kiosk.env
# transform both land in the log - enough to pin the mapping exactly.
capture_tap() { # $1=label - prompt text should fit one line
  "$FBINK_BIN" "$1" >/dev/null 2>&1
  ( "$KIOSK_DIR/bin/wait_tap" "$TOUCH" 12 >/tmp/tapc.out 2>&1; \
    echo "rc=$?" >/tmp/tapc.rc ) &
  TP=$!
  sleep 14
  if kill -0 $TP 2>/dev/null; then
    say "tap capture [$1]: WEDGED (still running after 14s)"
    kill -9 $TP 2>/dev/null; killall wait_tap 2>/dev/null
  else
    say "tap capture [$1]: $(cat /tmp/tapc.rc 2>/dev/null) raw: $(cat /tmp/tapc.out 2>/dev/null | head -n 1)"
  fi
}
capture_tap "TAP TOP-LEFT CORNER"
capture_tap "TAP TOP-RIGHT CORNER"
"$FBINK_BIN" "TAP: done, reconnect USB." >/dev/null 2>&1

# Last native-loop syslog lines, if any survive the reboot
p "grep kiosk-native /var/log/messages 2>/dev/null | tail -20"

say "=== native diagnostics done ==="
exit 0
