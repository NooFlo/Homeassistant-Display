#!/bin/sh
# KUAL: Start Native Kiosk.
#
# Takes over the screen from the Amazon framework (level-B integration):
# freezes the framework GUI, runs the native render loop in the
# foreground, and restores the framework when it exits.
#
# powerd, wifid and appmgrd stay running - they provide battery, WiFi
# and suspend plumbing the loop needs. Only the Java GUI is replaced.
#
# PW1 (5.6.x): the framework GUI may be `cvm`, not `lab126_gui` - both
# are tried and the match is logged. Touch /mnt/us/DISABLE_FREEZE to
# skip freezing entirely (bring-up mode: no unresponsive-device lockout).

. /mnt/us/kiosk/kiosk.env

rm -f /mnt/us/DISABLE_KIOSK

LOG=/mnt/us/kiosk/kiosk.log
logmesg() {
  logger -t kindle-native "$1" 2>/dev/null
  echo "$(date '+%Y-%m-%d %H:%M:%S') kindle-native: $*" >> "$LOG"
}

# Kill leftovers from a previous run so two loops never fight.
killall kiosk-native.sh 2>/dev/null
killall wait_tap 2>/dev/null

# Keep the framework's own idle/screenblanking out of the way.
lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null

FROZEN_PID=""
if [ -e /mnt/us/DISABLE_FREEZE ]; then
  logmesg "DISABLE_FREEZE set: framework stays live (bring-up mode)"
else
  for NAME in lab126_gui cvm; do
    PID=$(pidof "$NAME" | tr ' ' '\n' | head -1)
    if [ -n "$PID" ]; then
      logmesg "freezing framework process $NAME (pid $PID)"
      kill -STOP "$PID" && FROZEN_PID="$PID"
      break
    fi
  done
  [ -n "$FROZEN_PID" ] || logmesg "no framework process matched (lab126_gui/cvm); running un-frozen"
fi

logmesg "starting native loop"
sh /mnt/us/kiosk/bin/kiosk-native.sh
RC=$?

logmesg "native loop exited (rc=$RC), restoring framework"
if [ -n "$FROZEN_PID" ]; then
  kill -CONT "$FROZEN_PID" 2>/dev/null
elif pidof lab126_gui >/dev/null; then
  killall -CONT lab126_gui 2>/dev/null
else
  killall -CONT cvm 2>/dev/null || \
    (initctl start lab126_gui 2>/dev/null; lipc-set-prop -i com.lab126.appmgrd start app://com.lab126.home 2>/dev/null)
fi
lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
exit $RC
