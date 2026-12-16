#!/bin/bash
# Resets the CI simulator between the unit-test run and the UI-test run: shut it down, kill the
# simulator services (stale ones made later launches hang), wipe it, boot, warm it up again.
# Usage: reset_sim.sh <SIM_UDID> <path to GufyPlayer.app>. Never fails the job.
UDID="$1"
APP="$2"
DIR="$(cd "$(dirname "$0")" && pwd)"

xcrun simctl shutdown "$UDID" 2>&1 || true
# Stale simulator helpers; they start again on demand.
killall -9 com.apple.CoreSimulator.CoreSimulatorService 2>/dev/null || true
sleep 3
xcrun simctl erase "$UDID" 2>&1 || echo "::warning::simulator erase failed"
bash "$DIR/warm_sim.sh" "$UDID" "$APP"
exit 0
