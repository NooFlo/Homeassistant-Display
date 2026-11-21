#!/bin/sh
# Escape hatch: stop the native loop, restore the reader.
# PW1: unfreeze cvm as well as lab126_gui (whichever start_native froze).
pkill -f kiosk-native.sh 2>/dev/null
killall wait_tap 2>/dev/null
killall -CONT lab126_gui 2>/dev/null
killall -CONT cvm 2>/dev/null
lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
echo "Native kiosk stopped; framework restored."
