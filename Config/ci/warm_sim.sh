#!/bin/bash
# Boots the CI simulator and warms it up (install the app, launch it once, stop it) so the
# first UI test does not meet a cold SpringBoard ("Application does not have a process ID").
# Usage: warm_sim.sh <SIM_UDID> <path to GufyPlayer.app>. Never fails the job: a warm-up
# problem only prints a warning. Each step has a time limit so nothing can hang.
UDID="$1"
APP="$2"

# Run a command, kill it after $1 seconds (macOS has no `timeout`).
limited() {
  local secs="$1"; shift
  "$@" &
  local pid=$!
  ( sleep "$secs"; kill -9 "$pid" 2>/dev/null ) &
  local watcher=$!
  wait "$pid"; local rc=$?
  kill "$watcher" 2>/dev/null
  wait "$watcher" 2>/dev/null
  return $rc
}

xcrun simctl boot "$UDID" 2>&1 || true
limited 240 xcrun simctl bootstatus "$UDID" -b || echo "::warning::simulator boot status did not finish"
if [ -d "$APP" ]; then
  limited 120 xcrun simctl install "$UDID" "$APP" || echo "::warning::warm-up install failed"
  out=$(limited 60 xcrun simctl launch "$UDID" xyz.gufy.player) || echo "::warning::warm-up launch failed"
  echo "$out"
  pid=$(echo "$out" | awk -F': ' '/xyz.gufy.player:/ {print $2}')
  sleep 8
  # A hung terminate left the app stuck, and the test's own launch then failed ("Failed to launch",
  # run 49044493729). Simulator apps are host processes, so kill it by pid instead.
  if ! limited 30 xcrun simctl terminate "$UDID" xyz.gufy.player; then
    echo "::warning::warm-up terminate hung, killing app pid ${pid:-unknown}"
    [ -n "$pid" ] && kill -9 "$pid" 2>/dev/null
  fi
fi
echo "Simulator warm-up done"
exit 0
