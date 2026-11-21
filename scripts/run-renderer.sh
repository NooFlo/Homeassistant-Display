#!/bin/sh
# run-renderer.sh - foreground/debug runner for the native-mode renderer.
#
# The persistent instance is the LaunchAgent com.noolflo.kindle-renderer
# (runtime copy in ~/Library/Application Support/kindle-kiosk — macOS
# TCC bars launchd from reading ~/Downloads). Push repo changes into the
# runtime copy with:
#   bash scripts/sync-renderer.sh
# then restart the agent:
#   launchctl kickstart -k gui/$(id -u)/com.noolflo.kindle-renderer
#
# Log: /tmp/kindle-renderer.log

APP="$HOME/Library/Application Support/kindle-kiosk"
exec sh "$APP/run-renderer.sh"
