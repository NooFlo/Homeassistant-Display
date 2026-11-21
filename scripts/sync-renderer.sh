#!/bin/sh
# sync-renderer.sh - copy the renderer runtime into ~/Library/Application
# Support/kindle-kiosk/ (macOS TCC bars launchd agents from reading
# ~/Downloads, so the LaunchAgent runs from an unprotected copy).
#
# Run this after pulling changes or editing renderer/config.json.

set -e
REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
APP="$HOME/Library/Application Support/kindle-kiosk"

mkdir -p "$APP/generated"
cp "$REPO_ROOT/renderer/renderer.py" "$APP/"
cp "$REPO_ROOT/renderer/config.json"  "$APP/"
cp "$REPO_ROOT/.env"                  "$APP/.env"
cp "$APP/run-renderer.sh"             "$APP/run-renderer.sh" 2>/dev/null || true
echo "renderer runtime synced to $APP"
echo "reload with: launchctl kickstart -k gui/$(id -u)/com.noolflo.kindle-renderer"
