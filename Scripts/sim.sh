#!/bin/sh
# Builds MindWheel, installs it on a simulator and opens a screen against the fake Mac, then saves a screenshot.
#   Scripts/sim.sh [screen] [mode] [out.png]     e.g. Scripts/sim.sh backlog plan /tmp/backlog.png
# Start the fake Mac first: python3 Scripts/fake-mac/fake_mac.py
set -e
cd "$(dirname "$0")/.."
SCREEN=${1:-}
MODE=${2:-plan}
OUT=${3:-build/screen.png}
SIM=${SIM:-"iPhone 17 Pro"}
DD=${DD:-build/DerivedData}
INVITE_FILE=${INVITE_FILE:-build/fake-invite}
if [ -z "$SKIP_BUILD" ]; then
  xcodebuild -project MindWheel.xcodeproj -scheme MindWheel -destination "platform=iOS Simulator,name=$SIM" \
    -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO -quiet
fi
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl install "$SIM" "$DD"/Build/Products/Debug-iphonesimulator/MindWheel.app
xcrun simctl terminate "$SIM" dk.langkilde.mindwheel 2>/dev/null || true
INVITE=$(cat "$INVITE_FILE" 2>/dev/null || true)
SIMCTL_CHILD_MINDWHEEL_PAIR="$INVITE" SIMCTL_CHILD_MINDWHEEL_SCREEN="$SCREEN" SIMCTL_CHILD_MINDWHEEL_MODE="$MODE" \
  xcrun simctl launch "$SIM" dk.langkilde.mindwheel >/dev/null
sleep ${WAIT:-6}
xcrun simctl io "$SIM" screenshot "$OUT" >/dev/null
echo "$OUT"
