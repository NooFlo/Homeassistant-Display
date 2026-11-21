#!/bin/sh
# KUAL: Start Native Kiosk.
#
# PW1 5.6.x specifics (all learned the hard way, see kiosk.log rounds):
#   - SIGSTOPping cvm makes the lab126_gui_monitor watchdog core-dump
#     and respawn it within ~2 min ("software can't be started"):
#     STOP the monitor, then stop the GUI job cleanly.
#   - A stopped cvm releases the framebuffer AND its grab of the touch
#     input: eips owns the screen, wait_tap owns the taps.
#
# powerd, wifid, lipcd and friends stay running - they provide battery,
# WiFi, suspend and lipc plumbing the loop needs.

. /mnt/us/kiosk/kiosk.env

rm -f /mnt/us/DISABLE_KIOSK

LOG=/mnt/us/kiosk/kiosk.log
logmesg() {
  logger -t kindle-native "$1" 2>/dev/null
  echo "$(date '+%Y-%m-%d %H:%M:%S') kindle-native: $*" >> "$LOG"
}

# Kill a leftover loop from a previous run (pidfile - killall cannot
# match it, the process shows up as "sh").
PIDFILE=/mnt/us/kiosk/kiosk-native.pid
if [ -f "$PIDFILE" ]; then
  OLD=$(cat "$PIDFILE" 2>/dev/null)
  kill "$OLD" 2>/dev/null && logmesg "killed leftover loop pid $OLD"
  killall wait_tap 2>/dev/null
fi

# Keep the framework's own idle/screenblanking out of the way.
lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null

# 1. Disarm the GUI watchdog.
logmesg "stopping lab126_gui_monitor"
initctl stop lab126_gui_monitor >>"$LOG" 2>&1
logmesg "monitor: $(initctl status lab126_gui_monitor 2>&1 | head -n 1)"

# 2. Stop the GUI job cleanly (no core dump, no grab left behind).
logmesg "stopping lab126_gui"
initctl stop lab126_gui >>"$LOG" 2>&1
sleep 2
if pidof cvm >/dev/null 2>&1; then
  logmesg "cvm still alive after stop - SIGSTOP fallback"
  CVM=$(pidof cvm | tr ' ' '\n' | head -1)
  kill -STOP "$CVM" 2>/dev/null
fi

logmesg "starting native loop"
sh /mnt/us/kiosk/bin/kiosk-native.sh
RC=$?

logmesg "native loop exited (rc=$RC), restoring framework"
initctl start lab126_gui >>"$LOG" 2>&1
initctl start lab126_gui_monitor >>"$LOG" 2>&1
lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
exit $RC
