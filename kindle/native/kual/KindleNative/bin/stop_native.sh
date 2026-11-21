#!/bin/sh
# Escape hatch: stop the native loop, restore the reader.
# The engine's own trap restores the GUI; here we just make sure it
# dies and both upstart jobs come back even if the engine misbehaves.
PIDFILE=/mnt/us/kiosk/kiosk-native.pid
[ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
sleep 2
[ -f "$PIDFILE" ] && kill -9 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null
killall wait_tap 2>/dev/null
initctl start lab126_gui >>/mnt/us/kiosk/initctl.log 2>&1
initctl start lab126_gui_monitor >>/mnt/us/kiosk/initctl.log 2>&1
lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
echo "Native kiosk stopped; framework restored."
