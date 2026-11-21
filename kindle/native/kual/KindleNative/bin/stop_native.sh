#!/bin/sh
# Escape hatch: stop the native loop, restore the reader (PW1: GUI is
# stopped via upstart, not frozen - restore both jobs).
PIDFILE=/mnt/us/kiosk/kiosk-native.pid
[ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
killall wait_tap 2>/dev/null
initctl start lab126_gui >>/mnt/us/kiosk/kiosk.log 2>&1
initctl start lab126_gui_monitor >>/mnt/us/kiosk/kiosk.log 2>&1
lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
echo "Native kiosk stopped; framework restored."
