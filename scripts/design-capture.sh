#!/bin/bash
# Saves screenshots of the main screens, including the Dynamic Island and Lock Screen activity.
# usage: scripts/design-capture.sh <simulator-id> <output-folder> [test names...]
# Test names are the methods of FoLogUITests/DesignCaptureUITests (default: all).
# Needs a test build in FOLOG_DERIVED (default: work/DerivedData); `scripts/dev.sh capture` makes one first.
set -euo pipefail
cd "$(dirname "$0")/.."
SIM=$1; OUT=$2; shift 2
mkdir -p "$OUT"
ARGS=()
if [ $# -eq 0 ]; then ARGS+=("-only-testing:FoLogUITests/DesignCaptureUITests"); fi
for name in "$@"; do ARGS+=("-only-testing:FoLogUITests/DesignCaptureUITests/$name"); done
TEST_RUNNER_FOLOG_SHOTS="$OUT" xcodebuild -project FoLog.xcodeproj -scheme FoLog \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "${FOLOG_DERIVED:-work/DerivedData}" \
  test-without-building "${ARGS[@]}" 2>&1 | awk '/Test Case .*(passed|failed)|error:|\*\* TEST/'
ls "$OUT"
