#!/bin/bash
# One entry point for building, testing and looking at FoLog.
set -euo pipefail
cd "$(dirname "$0")/.."

SIM_NAME=${FOLOG_SIM:-FoLog iPhone 17 Pro}
DERIVED=${FOLOG_DERIVED:-work/DerivedData}
BUNDLE=jp.folog.app
CAPTURE_TESTS=FoLogUITests/DesignCaptureUITests.swift

usage() {
  cat <<EOF
usage: scripts/dev.sh <command>

  build                        Simulator build
  test [Target[/Class[/test]]…]  build, then run the unit tests (FoLogTests, seconds) or the tests named,
                               e.g. "test FoLogUITests/ClipUITests". "test --all" runs every UI test too (20 minutes or more)
  device-build                 unsigned iOS device build (code the Simulator build leaves out)
  launch <preset> [args…]      install and open a screen; "launch --list" shows presets and arguments
  appearance dark|light        Simulator appearance
  capture <folder> [tests…]    screenshots through DesignCaptureUITests; "capture --list" shows tests
  motion <folder> <seconds> <fps> <preset> [args…]   frame-by-frame contact sheets of a launch (needs ffmpeg)
  check                        fast lints, no build (scripts/check.sh)

The project file is regenerated from project.yml before every build, so new files are picked up.
Only one build or test may use $DERIVED at a time; a second one stops with a message.
FOLOG_SIM picks the Simulator (default "$SIM_NAME"), FOLOG_DERIVED the build folder.
EOF
}

generate() { xcodegen generate --quiet; }

lock() {
  local dir="$DERIVED.lock"
  mkdir -p "$(dirname "$dir")"
  if ! mkdir "$dir" 2>/dev/null; then
    local pid; pid=$(cat "$dir/pid" 2>/dev/null || true)
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      echo "error: $DERIVED is in use by another build or test (pid $pid). Wait for it, or set FOLOG_DERIVED." >&2
      exit 75
    fi
    rm -rf "$dir"; mkdir "$dir"
  fi
  echo $$ > "$dir/pid"
  trap 'rm -rf "'"$dir"'"' EXIT
}

xcb() {
  xcodebuild -project FoLog.xcodeproj -scheme FoLog -destination "platform=iOS Simulator,name=$SIM_NAME" \
    -derivedDataPath "$DERIVED" COMPILER_INDEX_STORE_ENABLE=NO ONLY_ACTIVE_ARCH=YES "$@"
}

# Keeps the lines that say what happened; the full log stays in work/last-xcodebuild.log.
brief() {
  mkdir -p work
  tee work/last-xcodebuild.log | grep -E "error:|warning: unre|Test Case .*(passed|failed)|Executed [0-9]+ tests|\*\* [A-Z ]+ \*\*" || true
  return "${PIPESTATUS[0]}"
}

sim_id() {
  xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime in json.load(sys.stdin)["devices"].values():
    for device in runtime:
        if device["name"] == name:
            print(device["udid"]); sys.exit(0)
sys.exit("error: no Simulator named " + repr(name) + ". Set FOLOG_SIM.")' "$SIM_NAME"
}

prepare_simulator() {
  local sim=$1
  local app="$DERIVED/Build/Products/Debug-iphonesimulator/FoLog.app"
  [ -d "$app" ] || { echo "error: no build at $app. Run: scripts/dev.sh build" >&2; exit 66; }
  xcrun simctl bootstatus "$sim" -b >/dev/null
  xcrun simctl install "$sim" "$app"
}

source_flags() { grep -rhoE '"--[a-z][a-z0-9-]+"' FoLog FoLogWidgets | tr -d '"' | sort -u; }

preset_args() {
  local preview="--ui-test --design-preview --reset-controls"
  case "$1" in
    home) echo "$preview" ;;
    focus) echo "$preview --design-focus" ;;
    focus-target) echo "$preview --design-focus --design-focus-target" ;;
    reflection) echo "$preview --design-reflection" ;;
    reflection-no-ai) echo "$preview --design-reflection --design-no-ai" ;;
    friends) echo "$preview --design-friends" ;;
    records) echo "$preview --intent-records" ;;
    invite) echo "$preview --design-invite" ;;
    cards) echo "$preview --design-cards" ;;
    group-invitation) echo "$preview --design-group-invitation" ;;
    schedules) echo "$preview --design-schedules" ;;
    onboarding) echo "--ui-test" ;;
    onboarding-focus|onboarding-name|onboarding-model|onboarding-goal|onboarding-ready) echo "--ui-test --onboarding-step ${1#onboarding-}" ;;
    *) return 1 ;;
  esac
}
PRESETS="home focus focus-target reflection reflection-no-ai friends records invite cards group-invitation schedules onboarding onboarding-focus onboarding-name onboarding-model onboarding-goal onboarding-ready"

launch_args() {
  local preset=$1; shift
  local args; args=$(preset_args "$preset") || { echo "error: unknown preset '$preset'. Try: scripts/dev.sh launch --list" >&2; exit 64; }
  local flags; flags=$(source_flags)
  for arg in "$@"; do
    case "$arg" in --*) grep -qxF -- "$arg" <<<"$flags" || { echo "error: the app has no launch argument '$arg'. Try: scripts/dev.sh launch --list" >&2; exit 64; } ;; esac
  done
  echo "$args $*"
}

command=${1:-help}; shift || true
case "$command" in
  build)
    lock; generate; xcb build | brief ;;
  test)
    lock; generate
    only=()
    if [ $# -eq 0 ]; then only+=("-only-testing:FoLogTests"); fi
    for name in "$@"; do [ "$name" = --all ] || only+=("-only-testing:$name"); done
    xcb build-for-testing | brief
    xcb test-without-building ${only[@]+"${only[@]}"} | brief ;;
  device-build)
    DERIVED=${FOLOG_DERIVED:-work/DerivedDataDevice}; lock; generate
    xcodebuild -project FoLog.xcodeproj -scheme FoLog -destination 'generic/platform=iOS' \
      -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO build | brief ;;
  launch)
    if [ "${1:-}" = --list ] || [ $# -eq 0 ]; then
      echo "presets:"; for p in $PRESETS; do printf '  %-18s %s\n' "$p" "$(preset_args "$p")"; done
      echo "launch arguments the app reads (add after the preset):"; source_flags | sed 's/^/  /'
      exit 0
    fi
    args=$(launch_args "$@")
    sim=$(sim_id)
    prepare_simulator "$sim"
    xcrun simctl terminate "$sim" "$BUNDLE" >/dev/null 2>&1 || true
    # shellcheck disable=SC2086
    xcrun simctl launch "$sim" "$BUNDLE" $args ;;
  appearance)
    case "${1:-}" in dark|light) xcrun simctl ui "$(sim_id)" appearance "$1" ;; *) usage; exit 64 ;; esac ;;
  capture)
    if [ "${1:-}" = --list ]; then sed -nE 's/^ *func (test[A-Za-z0-9]+)\(\).*/\1/p' "$CAPTURE_TESTS"; exit 0; fi
    [ $# -ge 1 ] || { usage; exit 64; }
    out=$1; shift
    known=$(sed -nE 's/^ *func (test[A-Za-z0-9]+)\(\).*/\1/p' "$CAPTURE_TESTS")
    for name in "$@"; do
      grep -qxF "$name" <<<"$known" || { echo "error: no capture test '$name'. Try: scripts/dev.sh capture --list" >&2; exit 64; }
    done
    lock; generate; xcb build-for-testing | brief
    FOLOG_DERIVED="$DERIVED" scripts/design-capture.sh "$(sim_id)" "$out" "$@" ;;
  motion)
    [ $# -ge 4 ] || { usage; exit 64; }
    out=$1; seconds=$2; fps=$3; shift 3
    args=$(launch_args "$@")
    sim=$(sim_id)
    prepare_simulator "$sim"
    # shellcheck disable=SC2086
    scripts/motion-capture.sh "$sim" "$out" "$seconds" "$fps" $args ;;
  check) exec scripts/check.sh "$@" ;;
  help|-h|--help) usage ;;
  *) usage; exit 64 ;;
esac
