#!/bin/sh
# kiosk-native.sh - the framework-less native loop ("TRMNL with a screen").
#
# Runs alongside this loop:
#
#   fetch PNG + region map from the server renderer
#     -> paint the PNG (FBInk, full refresh on change)
#     -> wait for a tap (evdev)
#          tap  -> look the region up in the map -> POST the region's
#                  HA service call -> re-render (server + repaint)
#          idle -> presence check (light sleep, poll input_boolean.kindle_wake)
#                  -> deep sleep (RTC alarm) with no presence
#
# The UI lives entirely on the server: the renderer emits
#   /generated/dashboard.png  - the current dashboard image
#   /generated/dashboard.map  - TSV touch-region -> service-call map:
#       x, y, w, h, domain, service, entity, json-payload
# This loop is UI-agnostic; changing the dashboard changes nothing here.
#
# Started by the KindleNative KUAL entry, which stops lab126_gui first
# and restores it on exit.

KIOSK_DIR=/mnt/us/kiosk
. "$KIOSK_DIR/kiosk.env" 2>/dev/null || . ./kiosk.env

IMG="$KIOSK_DIR/dash.png"
IMG_NEW="$KIOSK_DIR/dash.png.new"
MAP="$KIOSK_DIR/dash.map"
MAP_NEW="$KIOSK_DIR/dash.map.new"
BASE="http://$SERVER_IP:$SERVER_PORT"
LAST_PAINT_MD5=""

# On-screen logging goes nowhere fast on an e-ink kiosk; write both
# syslog (kindle-native tag) and the USB-readable kiosk.log.
log() {
  logger -t kiosk-native "$1" 2>/dev/null
  echo "$(date '+%Y-%m-%d %H:%M:%S') kiosk-native: $1" >> "$KIOSK_DIR/kiosk.log"
}

# ---- painting ---------------------------------------------------

# PW1 (5.6.1.1): paint via the STOCK eips -g (full-flash draw of a PNG).
# The only working local fbink vintage is koreader's ancient build:
# text prints fine but `fbink -i` exits 255 silently on this 2.6.31
# kernel/glibc 2.12 firmware; newer prebuilts need newer glibc.
# eips stays the fallback on devices where fbink -i works (EY21).
paint() {
  eips -g "$IMG" >/tmp/paint1.err 2>&1 && return 0
  RC1=$?
  "$FBINK_BIN" -i "$IMG" >/tmp/paint2.err 2>&1 && return 0
  RC2=$?
  log "paint FAILED eips rc=$RC1 err=$(head -n 1 /tmp/paint1.err 2>/dev/null) | fbink rc=$RC2 err=$(head -n 1 /tmp/paint2.err 2>/dev/null)"
  return 1
}

# Content-conditional refresh: fetch new assets, repaint only when the
# image actually changed (the renderer's ETag discipline made simple).
fetch_and_paint() {
  wget -q -O "$IMG_NEW" "$BASE/generated/dashboard.png" && mv "$IMG_NEW" "$IMG" \
    || log "fetch IMG FAILED rc=$? (wget gone? server down?)"
  wget -q -O "$MAP_NEW" "$BASE/generated/dashboard.map" 2>/dev/null && mv "$MAP_NEW" "$MAP"
  NEW_MD5=$(md5sum "$IMG" 2>/dev/null | cut -d' ' -f1)
  if [ "$NEW_MD5" != "$LAST_PAINT_MD5" ]; then
    paint
    LAST_PAINT_MD5=$NEW_MD5
  fi
}

# ---- HA plumbing (busybox-safe) -----------------------------------

wake_state() {
  RESP=$(printf 'GET /wake HTTP/1.0\r\nHost: %s\r\n\r\n' "$SERVER_IP" | \
    nc "$SERVER_IP" "$SERVER_PORT" 2>/dev/null | tail -1)
  case "$RESP" in
    *'"state": "on"'*|*'"state":"on"'*)  echo on ;;
    *) echo off ;;
  esac
}

# Generic service call from a region map line:
#   x y w h | domain | service | entity | payload-json
http_post_service() {
  PAYLOAD=$(printf '{"entity_id": "%s", %s}' "$3" "$4")
  printf 'POST /api/services/%s/%s HTTP/1.0\r\nHost: %s\r\nContent-Type: application/json\r\nContent-Length: %s\r\n\r\n%s' \
    "$1" "$2" "$SERVER_IP" "${#PAYLOAD}" "$PAYLOAD" | \
    nc "$SERVER_IP" "$SERVER_PORT" >/dev/null 2>&1
}

push_battery() {
  BATT=$(gasgauge-info -s 2>/dev/null | tr -dc '0-9')
  [ -z "$BATT" ] && return 0
  PAYLOAD=$(printf '{"state": "%s", "attributes": {"unit_of_measurement": "%%", "friendly_name": "Kindle Battery"}}' "$BATT")
  printf 'POST /api/states/%s HTTP/1.0\r\nHost: %s\r\nContent-Type: application/json\r\nContent-Length: %s\r\n\r\n%s' \
    "$BATT_ENTITY" "$SERVER_IP" "${#PAYLOAD}" "$PAYLOAD" | \
    nc "$SERVER_IP" "$SERVER_PORT" >/dev/null 2>&1
  log "battery pushed: $BATT%"
}

# ---- touch regions -------------------------------------------------

# TAB-separated map; field split must treat the payload as one field.
T="$(printf '\t')"

find_region() { # $1=x $2=y -> sets REGION_* or returns 1
  awk -v tx="$1" -v ty="$2" -F"$T" \
    '$1+0 <= tx && tx <= $1+0+$3+0 && $2+0 <= ty && ty <= $2+0+$4+0 \
     { print $5; print $6; print $7; print $8; exit }' "$MAP"
}

# Raw evdev taps must be rotated into the framebuffer's coordinate
# system (the PW1 panel runs at fb rotation 270; see kiosk.env TAP_*):
#   TAP_ROT=0          TX=X            TY=Y
#   TAP_ROT=90  (CCW)  TX=Y            TY=TAP_RX-1-X
#   TAP_ROT=180        TX=TAP_RX-1-X   TY=TAP_RY-1-Y
#   TAP_ROT=270 (CW)   TX=TAP_RY-1-Y   TY=X
tap_map() { # $1=raw X $2=raw Y -> echo "TX TY"
  case "$TAP_ROT" in
    90)  echo "$2 $((TAP_RX - 1 - $1))" ;;
    180) echo "$((TAP_RX - 1 - $1)) $((TAP_RY - 1 - $2))" ;;
    270) echo "$((TAP_RY - 1 - $2)) $1" ;;
    *)   echo "$1 $2" ;;
  esac
}

handle_tap() { # $1=x $2=y (fb coordinates)
  R=$(find_region "$1" "$2")
  [ -z "$R" ] && { log "tap ($1,$2) -> no region"; return 0; }
  DOMAIN=$(echo "$R" | sed -n 1p)
  SERVICE=$(echo "$R" | sed -n 2p)
  ENTITY=$(echo "$R" | sed -n 3p)
  PAYLOAD=$(echo "$R" | sed -n 4p)
  [ -n "$DOMAIN" ] || return 0
  log "tap ($1,$2) -> $DOMAIN.$SERVICE $ENTITY"
  http_post_service "$DOMAIN" "$SERVICE" "$ENTITY" "$PAYLOAD"
}

# ---- deep sleep ---------------------------------------------------

deep_sleep() {
  log "deep sleep (alarm in ${ALARM}s)"
  NOW=$(date +%s)
  echo $((NOW + ALARM)) > "$RTC/wakealarm" 2>/dev/null
  echo mem > /sys/power/state
  log "woke from deep sleep"
}

# ---- debugger access ---------------------------------------------

cleanup() {
  rm -f "$KIOSK_DIR/kiosk-native.pid"
  log "exiting, restoring framework"
  if [ "$GUI_STOPPED" = "1" ]; then
    initctl start lab126_gui >>"$KIOSK_DIR/initctl.log" 2>&1
    initctl start lab126_gui_monitor >>"$KIOSK_DIR/initctl.log" 2>&1
  fi
  [ -n "$GUI_FROZEN_PID" ] && kill -CONT "$GUI_FROZEN_PID" 2>/dev/null
  lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
  exit 0
}

# ---- main loop ---------------------------------------------------

# Take the screen: disarm the watchdog, stop the GUI, wait for it to
# be GONE (a frozen cvm keeps its input grab and gets core-dumped).
initctl stop lab126_gui_monitor >>"$KIOSK_DIR/initctl.log" 2>&1
( initctl stop lab126_gui >>"$KIOSK_DIR/initctl.log" 2>&1 ) &
N=0
while pidof cvm >/dev/null 2>&1; do
  sleep 1
  N=$((N + 1))
  [ $N -ge 25 ] && break
done
GUI_STOPPED=1
GUI_FROZEN_PID=""
if pidof cvm >/dev/null 2>&1; then
  log "cvm survived stop - SIGSTOP fallback (unreliable on 5.6.x)"
  GUI_STOPPED=0
  GUI_FROZEN_PID=$(pidof cvm | tr ' ' '\n' | head -1)
  kill -STOP "$GUI_FROZEN_PID" 2>/dev/null
fi

# Startup probes (one debug round each; NOTE: 5.6.x busybox ash has no
# `command` builtin, so probe with `which` - a `command -v` round lied
# about wget/nc/md5sum being missing while all fetches succeeded).
FBINKV=$("$FBINK_BIN" -h 2>&1 | head -n 1)
log "started: fbink=$FBINK_BIN -> $FBINKV"
log "fbink banner: $("$FBINK_BIN" -h 2>&1 | head -n 3 | tail -n 1)"
[ -x "$KIOSK_DIR/bin/wait_tap" ] || log "wait_tap MISSING at $KIOSK_DIR/bin/wait_tap"
[ -n "$(which md5sum)" ] || log "md5sum MISSING (repaint guard will never paint)"
[ -n "$(which nc)" ] || log "nc MISSING (wake/service calls will fail)"
[ -n "$(which wget)" ] || log "wget MISSING (fetching will fail)"
log "touch=$TOUCH rtc=$RTC server=$SERVER_IP:$SERVER_PORT"
log "fb: $(cat /proc/fb 2>/dev/null)"

# Pidfile so KUAL entries can kill a leftover loop reliably
# (the process name shows up as "sh"; killall cannot match it).
echo $$ > "$KIOSK_DIR/kiosk-native.pid"
trap cleanup TERM INT EXIT

push_battery
fetch_and_paint

IDLE_COUNT=0
LIGHT_COUNT=0
WAS_AWAKE=off

if [ -e /mnt/us/DISABLE_SLEEP ]; then
  log "DISABLE_SLEEP set: staying awake"
fi

while true; do
  if COORDS=$("$KIOSK_DIR/bin/wait_tap" "$TOUCH" "$POLL" 2>/dev/null); then
    # A tap is activity: act + refresh. Log raw + transformed coords:
    # the PW1 bring-up calibration relies on seeing both.
    X=$(echo "$COORDS" | cut -d' ' -f1)
    Y=$(echo "$COORDS" | cut -d' ' -f2)
    log "raw tap ($X,$Y) rot=$TAP_ROT -> $(tap_map "$X" "$Y")"
    handle_tap $(tap_map "$X" "$Y")
    sleep 2          # let HA settle, then pick up the fresh render
    fetch_and_paint
    IDLE_COUNT=0
    LIGHT_COUNT=0
    continue
  fi

  IDLE_COUNT=$((IDLE_COUNT + POLL))
  STATE=$(wake_state)

  if [ "$STATE" = "on" ] && [ "$WAS_AWAKE" = "off" ]; then
    log "presence wake: refreshing"
    fetch_and_paint
    IDLE_COUNT=0
  fi
  WAS_AWAKE=$STATE
  [ "$STATE" = "on" ] && LIGHT_COUNT=$((LIGHT_COUNT + POLL))

  # Periodic refresh while awake (weather/clock/sensor drift).
  fetch_and_paint
  push_battery

  if [ $IDLE_COUNT -ge $IDLE ] && [ ! -e /mnt/us/DISABLE_SLEEP ]; then
    if [ "$STATE" = "on" ] && [ $LIGHT_COUNT -lt $LIGHT_SLEEP_MAX ]; then
      : # light sleep: keep polling, screen live, touch armed
    else
      push_battery
      deep_sleep
      fetch_and_paint   # resume: refresh from resume time
      IDLE_COUNT=0
      LIGHT_COUNT=0
    fi
  fi
done
