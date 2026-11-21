#!/bin/sh
# KUAL: Start Native Kiosk (launcher).
#
# PW1 lesson (kiosk.log 13:54): stopping lab126_gui from a KUAL action
# kills the action itself - KUAL kindlets are children of the GUI we
# are stopping - leaving a dead launcher and a black screen.
#
# So this launcher only kills leftovers and spawns the engine DETACHED
# (nohup + background, reparented to init). The engine itself stops the
# GUI, waits for cvm to be gone, then owns screen and touch; it restores
# the GUI on exit (trap).

. /mnt/us/kiosk/kiosk.env

LOG=/mnt/us/kiosk/kiosk.log
logmesg() {
  logger -t kindle-native "$1" 2>/dev/null
  echo "$(date '+%Y-%m-%d %H:%M:%S') kindle-native: $*" >> "$LOG"
}

# Kill a leftover loop first - but gently: the engine's own traps do
# the GUI restoration, so a TERM is all that's needed.
PIDFILE=/mnt/us/kiosk/kiosk-native.pid
if [ -f "$PIDFILE" ]; then
  OLD=$(cat "$PIDFILE" 2>/dev/null)
  kill "$OLD" 2>/dev/null && logmesg "killed leftover loop pid $OLD"
  sleep 2
  kill -9 "$OLD" 2>/dev/null
fi

rm -f /mnt/us/DISABLE_KIOSK

nohup sh /mnt/us/kiosk/bin/kiosk-native.sh >/dev/null 2>&1 &
logmesg "native engine launched detached (pid $!)"
echo "Native kiosk launching..."
exit 0
