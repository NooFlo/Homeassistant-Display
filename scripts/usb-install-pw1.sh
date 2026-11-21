#!/bin/sh
# usb-install-pw1.sh - stage and (optionally) install the kiosk onto a
# Kindle Paperwhite 1 (firmware 5.6.x, USB-only: no SSH/USBNetwork).
#
# Usage:
#   bash scripts/usb-install-pw1.sh              # stage only -> dist/pw1-usb/
#   bash scripts/usb-install-pw1.sh /Volumes/Kindle   # stage + copy to USB
#
# Prerequisites:
#   - make -C kindle/native       (wait_tap arm binary; warns if missing)
#
# What goes to the device (USB drive = /mnt/us):
#   kiosk/kiosk.env            -> /mnt/us/kiosk/kiosk.env
#   kiosk/bin/*                -> /mnt/us/kiosk/bin/
#   extensions/KindleNative/   -> /mnt/us/extensions/KindleNative/
# On the Kindle then: KUAL -> KindleNative -> Start Native Kiosk

set -e
REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
STAGE="$REPO_ROOT/dist/pw1-usb"
VOL="${1:-}"

echo "==> Staging into $STAGE"
rm -rf "$STAGE"
mkdir -p "$STAGE/kiosk/bin" "$STAGE/extensions/KindleNative/bin"

cp "$REPO_ROOT/kindle/kiosk.env"                       "$STAGE/kiosk/"
cp "$REPO_ROOT/kindle/bin/kiosk-sleep.sh"              "$STAGE/kiosk/bin/"
cp "$REPO_ROOT/kindle/native/bin/kiosk-native.sh"      "$STAGE/kiosk/bin/"

if [ -f "$REPO_ROOT/kindle/native/bin/wait_tap" ]; then
  cp "$REPO_ROOT/kindle/native/bin/wait_tap"           "$STAGE/kiosk/bin/"
else
  echo "    WARNING: kindle/native/bin/wait_tap not built."
  echo "    Run: make -C kindle/native"
fi

cp "$REPO_ROOT/kindle/native/kual/KindleNative/config.xml" \
   "$REPO_ROOT/kindle/native/kual/KindleNative/menu.json"  "$STAGE/extensions/KindleNative/"
cp "$REPO_ROOT/kindle/native/kual/KindleNative/bin/start_native.sh" \
   "$REPO_ROOT/kindle/native/kual/KindleNative/bin/stop_native.sh" \
   "$STAGE/extensions/KindleNative/bin/"

# FBInk: reuse the binary already bundled with the on-device koreader
# (works on the PW1's 2.6-era kernel; the libkh build targets newer
# firmware). kiosk.env pins FBINK_BIN=/mnt/us/kiosk/bin/fbink.
if [ -n "$VOL" ] && [ -f "$VOL/koreader/fbink" ]; then
  cp "$VOL/koreader/fbink" "$STAGE/kiosk/bin/"
else
  echo "    NOTE: no koreader/fbink on the volume; native paint needs FBInk."
fi

# macOS writes AppleDouble ._ files onto FAT volumes; KUAL's scanner
# chokes on clutter, so drop them from what we staged/copied.
find "$STAGE" -name "._*" -delete

find "$STAGE" -type f | sort

if [ -n "$VOL" ]; then
  [ -d "$VOL" ] || { echo "error: $VOL is not a mounted volume"; exit 1; }
  echo "==> Copying onto $VOL"
  mkdir -p "$VOL/kiosk" "$VOL/extensions"
  cp -R "$STAGE/kiosk/."            "$VOL/kiosk/"
  cp -R "$STAGE/extensions/."       "$VOL/extensions/"
  find "$VOL/kiosk" "$VOL/extensions" -name "._*" -delete 2>/dev/null || true
  sync
  echo "==> Done. Eject, replug the Kindle's USB, then on the device:"
  echo "    KUAL -> KindleNative -> Start Native Kiosk"
fi
