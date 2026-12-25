#!/bin/bash
# Records what the app's main thread is doing during speed runs (SpeedProbe scenarios).
# A simulator app is an ordinary Mac process, so Apple's `sample` tool can watch it.
# usage: profile_app.sh <simulator id> <GufyPlayer.app> <out folder> <scenario>...
set -u
SIM="$1"; APP="$2"; OUT="$3"; shift 3
ID=xyz.gufy.player
mkdir -p "$OUT"
xcrun simctl install "$SIM" "$APP"
xcrun simctl launch --terminate-running-process "$SIM" $ID -FakePlex -ResetLook -SpeedRun prepare
sleep 90   # writes the made-up library and covers
for S in "$@"; do
  xcrun simctl terminate "$SIM" $ID 2>/dev/null
  sleep 3
  # Scrolling: record in the middle of it, not the launch (three runs of 10 to 30 s follow the launch).
  case "$S" in scroll-*)
    xcrun simctl launch "$SIM" $ID -FakePlex -ResetLook -SpeedRun "$S"
    sleep 12
    sudo sample GufyPlayer 12 2 -mayDie -file "$OUT/$S.txt" > /dev/null 2>&1
    sudo chmod a+r "$OUT/$S.txt" 2>/dev/null
    ls -l "$OUT/$S.txt"
    continue ;;
  esac
  # -wait: starts with the process, so the launch itself is recorded too
  sudo sample GufyPlayer 25 2 -wait -mayDie -file "$OUT/$S.txt" > /dev/null 2>&1 &
  WATCH=$!
  sleep 1
  xcrun simctl launch "$SIM" $ID -FakePlex -ResetLook -SpeedRun "$S"
  wait $WATCH
  sudo chmod a+r "$OUT/$S.txt" 2>/dev/null
  ls -l "$OUT/$S.txt"
done
xcrun simctl terminate "$SIM" $ID 2>/dev/null
exit 0
