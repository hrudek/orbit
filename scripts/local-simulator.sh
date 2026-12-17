#!/usr/bin/env bash
# Simulator smoke test on Linux: builds Orbit with x86sim's Xcode, checks the bundle, runs it on a local iPhone Duo
# through simbox and takes a screenshot. Setup and usage: README.md, "Local simulator on Linux".
# Usage: scripts/local-simulator.sh [--stop] [--build-only|--no-build]
#   --stop shuts the device down at the end (it stays warm otherwise); --build-only stops after the bundle checks;
#   --no-build runs the last build. scripts/local-extended.sh uses the last two.
set -euo pipefail
# shellcheck source=scripts/lib/local-sim.sh
source "$(dirname "$(realpath "$0")")/lib/local-sim.sh"

stop_device=false
build=true
run=true
for arg in "$@"; do
  case $arg in
    --stop) stop_device=true ;;
    --build-only) run=false ;;
    --no-build) build=false ;;
    -h|--help) sed -n '2,6p' "$(realpath "$0")"; exit 0 ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

bundle=dev.rudek.orbit

local_sim_init local-simulator
require_tools "$SIMBOX" "$X86SIM" "$XCODEGEN"

hold_sim_lock "$@"
report_lock_wait
mkdir -p "$out"

# Runs an x86sim command on the device for at most $1 seconds.
phone() {
  local seconds=$1
  shift
  timeout "$seconds" "$X86SIM" --phone "$DEVICE" "$@"
}

if [[ "$build" == true ]]; then
  timeout 120 "$XCODEGEN" generate --quiet
  step 'Generated the Xcode project'

  timeout 1800 "$X86SIM" tool xcodebuild build -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" \
    COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
    > "$out/build.log" 2>&1 \
    || { grep -E 'error:|BUILD FAILED' "$out/build.log" | head -40 || true; echo "Build failed, log: $out/build.log"; exit 1; }
  step 'Built Orbit with the Watch app and widgets'
fi

ios_app="$DERIVED/Build/Products/Debug-iphonesimulator/Orbit.app"
[[ -d "$ios_app" ]] || { echo "No build at $ios_app: run without --no-build first"; exit 1; }
[[ -d "$ios_app/Watch/OrbitWatch.app" ]] || { echo 'The iOS app does not embed the Watch app'; exit 1; }
# The face editor runs the complication's mini-app picker from the App Intents metadata of the widget
# extensions: the intent, the entity and its query must all be extracted there.
check_intents() {
  local appex=$1 metadata type
  metadata=$(find "$appex" -type d -name Metadata.appintents | head -n 1)
  [[ -n "$metadata" ]] || { echo "No App Intents metadata in $(basename "$appex")"; return 1; }
  for type in SelectMiniAppIntent MiniAppEntity MiniAppQuery; do
    grep -rqa "$type" "$metadata" || { echo "$type is missing from the App Intents metadata of $(basename "$appex")"; return 1; }
  done
}
check_intents "$ios_app/PlugIns/OrbitWidgets.appex"
echo 'Note: the App Intents check of OrbitWatchWidgets.appex is skipped on Linux (x86sim extracts no metadata for it).'
[[ "$run" == true ]] || exit 0

start_device
phone 60 status_bar override --time 9:41 >/dev/null 2>&1 || true
timeout 600 "$SIMBOX" native install "$DEVICE" "$ios_app" >/dev/null
step 'Booted and installed'

# x86sim translates the new build in the background after the install; a launch before it is done can crash
# in the translator, so a launch that dies is retried.
data=$(phone 60 get_app_container "$bundle" data)
marker="$data/tmp/orbit-ready"
# The device sees the host's root under /Volumes/SystemRoot.
examples="/Volumes/SystemRoot$PWD/docs/examples"
launched=false
running() {
  phone 60 pidof "$bundle" >/dev/null 2>&1
}
for attempt in 1 2 3; do
  (( attempt == 1 )) || sleep $(((attempt - 1) * 30))
  rm -f "$marker"
  if ! phone 180 launch --terminate-running-process "$bundle" \
    -OrbitDemoData YES -OrbitDemoMiniApps "$examples" -OrbitRoute overview >/dev/null; then
    echo "Launch $attempt: x86sim could not launch the app"
    continue
  fi
  waited=0
  until [[ -f "$marker" ]]; do
    if (( waited >= 90 )) || { (( waited % 5 == 4 )) && ! running; }; then
      break
    fi
    sleep 1
    waited=$((waited + 1))
  done
  # Still running a moment later: a crash right after the first frame fails too.
  sleep 5
  if [[ -f "$marker" ]] && running; then
    launched=true
    break
  fi
  echo "Launch $attempt: the app did not render home within 90s, or quit"
done
if [[ "$launched" != true ]]; then
  phone 120 logs "$bundle" --lines 40 --translator 15 || true
  exit 1
fi
step 'Launched and rendered home'

timeout 90 "$SIMBOX" native screenshot "$DEVICE" --out "$out/iphone-duo.png" >/dev/null \
  || echo 'Warning: no screenshot'
step 'Screenshot'
echo "Screenshot: $out/iphone-duo.png"

if [[ "$stop_device" == true ]]; then
  timeout 300 "$SIMBOX" native stop "$DEVICE" >/dev/null
  step 'Stopped the device'
fi
