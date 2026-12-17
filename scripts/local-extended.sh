#!/usr/bin/env bash
# Linux counterpart of .github/orbit/extended.sh: builds Orbit and its Apple-only tests with x86sim's Xcode, runs
# the tests on the local iPhone Duo, opens home on it and starts the Watch app on a paired Apple Watch.
# Usage: scripts/local-extended.sh [build|test|phone|watch|all]   (default all; README.md, "Local simulator on Linux")
# Every step holds the simulator lock: this machine can't take a boot beside a build or a second job's simulator.
set -euo pipefail

SIMBOX=${SIMBOX:-$HOME/code/simbox/.venv/bin/simbox}
X86SIM=${X86SIM:-$HOME/.local/share/simbox/engine/x86sim/current/x86sim.AppImage}
DEVICE=${DEVICE:-orbit-duo}
WATCH=${WATCH:-orbit-watch}
lock=${ORBIT_SIM_LOCK:-$HOME/.cache/orbit-sim.lock}

out=$(realpath -m "${OUT:-$(dirname "$0")/../build/local-extended}")
script=$(realpath "$0")
cd "$(dirname "$script")/.."
DERIVED=${DERIVED:-$HOME/.cache/orbit-derived/$(sha256sum <<< "$PWD" | cut -c1-12)}
export SIMBOX X86SIM DEVICE DERIVED OUT=$out
ios_app="$DERIVED/Build/Products/Debug-iphonesimulator/Orbit.app"
# The device sees the host's root under /Volumes/SystemRoot.
fixtures="/Volumes/SystemRoot$PWD/docs/examples"

for tool in "$SIMBOX" "$X86SIM"; do
  [[ -x "$tool" ]] || { echo "Missing $tool (see README.md, Local simulator on Linux)" >&2; exit 1; }
done

sb() {
  local seconds=$1
  shift
  timeout "$seconds" "$SIMBOX" "$@"
}
xs() {
  local seconds=$1
  shift
  timeout "$seconds" "$X86SIM" "$@"
}

mark=$SECONDS
step() {
  local took=$((SECONDS - mark))
  mark=$SECONDS
  echo "- $1 ($((took / 60))m $((took % 60))s)"
}

device_state() {
  sb 120 native devices --json | jq -r --arg name "$1" '.[] | select(.name == $name) | .state'
}
# Creates the device $1 from preset $2 when missing and boots it; a running device is used as it is. x86sim refuses
# a boot while the host is busy (load, memory): --wait-slot waits for it instead.
start_device() {
  local name=$1 preset=$2 state
  state=$(device_state "$name")
  if [[ -z "$state" ]]; then
    sb 600 native create "$name" --preset "$preset" --gpu auto
    state=$(device_state "$name")
  fi
  [[ "$state" == running ]] || sb 1900 native boot "$name" --timeout 1500 --wait-slot 300 \
    || { echo "Could not boot $name: see the error above"; exit 1; }
}
built() {
  [[ -d "$ios_app/Watch/OrbitWatch.app" ]] || { echo "No build at $ios_app: run scripts/local-extended.sh build"; exit 1; }
}

build() {
  bash scripts/local-simulator.sh --build-only
  mark=$SECONDS
  xs 1800 tool xcodebuild build-for-testing -project Orbit.xcodeproj -scheme OrbitTests -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" \
    COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
    > "$out/build-for-testing.log" 2>&1 \
    || { grep -E 'error:|BUILD FAILED' "$out/build-for-testing.log" | head -40 || true
         echo "Building the tests failed, log: $out/build-for-testing.log"; exit 1; }
  step 'Built OrbitTests for testing'
}

unit_tests() {
  local failed=0 sdk xctestrun
  built
  if ! sdk=$(xs 60 tool xcrun --sdk iphonesimulator --show-sdk-path 2> "$out/xcrun.log" | tail -n 1); then
    echo "The HealthKit check failed: x86sim found no iOS Simulator SDK, log: $out/xcrun.log"
    failed=1
  elif [[ -d "$sdk/System/Library/Frameworks/HealthKit.framework/Headers" ]]; then
    python3 -I .github/orbit/healthkit_types.py "$sdk/System/Library/Frameworks/HealthKit.framework/Headers" \
      docs/data-bindings.json || { echo "The HealthKit check failed against $sdk"; failed=1; }
  else
    echo "Note: the HealthKit check is skipped (no HealthKit headers at '$sdk')"
  fi
  step 'HealthKit types'

  xctestrun=$(find "$DERIVED/Build/Products" -maxdepth 1 -name 'OrbitTests_iphonesimulator*.xctestrun' | sort | tail -n 1)
  [[ -n "$xctestrun" ]] || { echo 'No OrbitTests .xctestrun: run scripts/local-extended.sh build'; exit 1; }
  start_device "$DEVICE" iphone-duo
  step "$DEVICE running"
  rm -rf "$out/tests"
  local status=0
  xs 1500 test "$DEVICE" --xctestrun "$xctestrun" --out "$out/tests" --junit "$out/tests/junit.xml" \
    > "$out/tests.log" 2>&1 || status=$?
  if [[ -f "$out/tests/junit.xml" ]]; then
    python3 -I - "$out/tests/junit.xml" <<'EOF'
import sys
import xml.etree.ElementTree as ET
cases = list(ET.parse(sys.argv[1]).getroot().iter("testcase"))
failed = [c for c in cases if c.find("failure") is not None or c.find("error") is not None]
print(f"{len(cases)} tests, {len(failed)} failed")
for case in failed:
    problem = case.find("failure") if case.find("failure") is not None else case.find("error")
    print(f"  FAILED {case.get('classname')}/{case.get('name')}: {(problem.get('message') or '').strip()[:200]}")
EOF
  fi
  case $status in
    0) ;;
    124) echo "The tests ran out of time, log: $out/tests.log"; failed=1 ;;
    *) tail -n 20 "$out/tests.log"; echo "Unit tests failed (exit $status), log: $out/tests.log"; failed=1 ;;
  esac
  step 'Apple-only unit tests'
  return "$failed"
}

phone_home() {
  built
  bash scripts/local-simulator.sh --no-build
}

pair_field() {
  xs 60 list pairs --json | jq -r --arg w "$WATCH" --arg p "$DEVICE" \
    "[.pairs[] | select(.watch.name == \$w and .phone.name == \$p)][0] | $1 // empty"
}
# Orbit's Watch app is a companion app: x86sim lets it launch only on a watch paired with the phone, after both
# booted with the pairing.
pair_devices() {
  local pair restart=false
  [[ -n "$(device_state "$WATCH")" ]] || sb 600 native create "$WATCH" --preset watch-12-46
  pair=$(pair_field .pair)
  if [[ -z "$pair" ]]; then
    pair=$(xs 120 pair "$WATCH" "$DEVICE" | tail -n 1)
    echo "Paired $WATCH with $DEVICE ($pair)"
    restart=true
  fi
  [[ "$(pair_field .active)" == true ]] || { xs 60 pair_activate "$pair" >/dev/null; restart=true; }
  [[ -z "$(pair_field '.restart_pending[]?')" ]] || restart=true
  # A pair that starts together stops together too: the phone then boots alone and stays up when the watch stops.
  [[ "$(pair_field .together)" != true ]] || xs 60 pair_set "$pair" --together off >/dev/null
  if [[ "$restart" == true ]]; then
    echo 'Restarting both devices so the pairing applies'
    sb 300 native stop "$WATCH" >/dev/null || true
    sb 300 native stop "$DEVICE" >/dev/null || true
  fi
}
# `simbox native boot` of the watch can wait for a home screen it never sees, so the boot only starts it and the
# watch counts as up once simbox reports it running.
start_watch() {
  local waited=0
  start_device "$DEVICE" iphone-duo
  if [[ "$(device_state "$WATCH")" != running ]]; then
    sb 900 native boot "$WATCH" --no-wait-home --wait-slot 300 >/dev/null \
      || { echo "Could not boot $WATCH: see the error above"; exit 1; }
  fi
  until [[ "$(device_state "$WATCH")" == running ]]; do
    (( waited < 900 )) || { echo "$WATCH is not running after 15 minutes"; exit 1; }
    sleep 10
    waited=$((waited + 10))
  done
}
watch_app() {
  local bundle=dev.rudek.orbit.watchkitapp attempt launched=false status=0
  built
  pair_devices
  start_watch
  step "$WATCH paired with $DEVICE and running"
  sb 600 native install "$WATCH" "$ios_app/Watch/OrbitWatch.app" >/dev/null
  step 'Watch app installed'
  # As on the phone, x86sim translates the new build in the background and an early launch can die: retried.
  for attempt in 1 2 3; do
    (( attempt == 1 )) || sleep $(((attempt - 1) * 30))
    if ! xs 180 --phone "$WATCH" launch --terminate-running-process "$bundle" \
      -OrbitDemoData YES -OrbitDemoMiniApps "$fixtures" > "$out/watch-launch.log" 2>&1; then
      echo "Launch $attempt: $(tail -n 1 "$out/watch-launch.log")"
      continue
    fi
    sleep "${SETTLE_SECONDS:-15}"
    if xs 60 --phone "$WATCH" pidof "$bundle" >/dev/null 2>&1; then
      launched=true
      break
    fi
    echo "Launch $attempt: the Watch app quit after launch"
  done
  if [[ "$launched" == true ]]; then
    step 'Watch app launched'
    sb 90 native screenshot "$WATCH" --out "$out/watch.png" >/dev/null || echo 'Warning: no Watch screenshot'
    step 'Watch screenshot'
    echo "Screenshot: $out/watch.png"
  else
    xs 120 --phone "$WATCH" logs "$bundle" --lines 40 --translator 15 > "$out/watch-app.log" 2>&1 || true
    echo "The Watch app did not stay up, log: $out/watch-app.log"
    status=1
  fi
  sb 300 native stop "$WATCH" >/dev/null || echo "Warning: could not stop $WATCH"
  [[ "$(device_state "$DEVICE")" == running ]] || echo "Warning: $DEVICE stopped with $WATCH"
  step "Stopped $WATCH"
  return "$status"
}

target=${1:-all}
case $target in
  build|test|phone|watch|all) ;;
  -h|--help) sed -n '2,5p' "$script"; exit 0 ;;
  *) echo "Unknown step: $target (build, test, phone, watch or all)" >&2; exit 2 ;;
esac

# Builds and simulators share the machine's memory with the other local jobs, so they take turns. flock -o keeps
# the lock out of the processes the script starts, so a device that stays booted does not hold it.
if [[ -z "${ORBIT_SIM_LOCKED_SINCE:-}" ]]; then
  mkdir -p "$(dirname "$lock")"
  flock -n "$lock" true || echo "Waiting for another simulator job ($lock)"
  status=0
  OUT=$out ORBIT_SIM_LOCKED_SINCE=$(date +%s) flock -o -w 2700 -E 75 "$lock" bash "$script" "$@" || status=$?
  (( status != 75 )) || echo "Another simulator job still holds $lock after 45 minutes" >&2
  exit "$status"
fi
mkdir -p "$out"
waited=$(($(date +%s) - ORBIT_SIM_LOCKED_SINCE))
(( waited < 2 )) || echo "- Took the simulator lock ($((waited / 60))m $((waited % 60))s)"

case $target in
  build) build ;;
  test) unit_tests ;;
  phone) phone_home ;;
  watch) watch_app ;;
  all)
    summary=()
    failed=0
    for name in build test phone watch; do
      echo "== $name"
      started=$SECONDS
      status=0
      ORBIT_SIM_LOCKED_SINCE=$(date +%s) bash "$script" "$name" || status=$?
      took=$((SECONDS - started))
      result=ok
      (( status == 0 )) || { result="FAILED (exit $status)"; failed=1; }
      summary+=("$(printf '%-6s %-18s %dm %02ds' "$name" "$result" $((took / 60)) $((took % 60)))")
      if [[ "$name" == build && "$status" != 0 ]]; then
        summary+=('test, phone and watch skipped: no build')
        break
      fi
    done
    { echo "== Summary ($((SECONDS / 60))m $((SECONDS % 60))s)"; printf '%s\n' "${summary[@]}"; } | tee "$out/summary.txt"
    exit "$failed"
    ;;
esac
