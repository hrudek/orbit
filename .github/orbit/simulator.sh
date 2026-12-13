#!/usr/bin/env bash
set -euo pipefail
: "${RUNNER_TEMP:?}"
here=$(cd "$(dirname "$0")" && pwd)
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
# Both designs in light and dark (shoot_designs): pull requests only; main builds, tests and takes the key screens.
shoot_designs=${SHOOT_DESIGNS:-false}
derived="$RUNNER_TEMP/DerivedData"
out="$RUNNER_TEMP/screenshots"
mkdir -p "$out" "$RUNNER_TEMP/simulator-logs"
bash "$here/prepare.sh"
cd "$here/../.."
python3 "$here/healthkit_types.py" \
  "$(xcrun --sdk iphonesimulator --show-sdk-path)/System/Library/Frameworks/HealthKit.framework/Headers" docs/data-bindings.json

build() {
  local scheme=$1 platform=$2
  xcodebuild build -project Orbit.xcodeproj -scheme "$scheme" -configuration Debug \
    -destination "generic/platform=$platform" -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
    > "$RUNNER_TEMP/simulator-logs/$scheme.log" 2>&1 \
    || { grep -E 'error:|BUILD FAILED' "$RUNNER_TEMP/simulator-logs/$scheme.log" | head -40; return 1; }
  echo "- Built $scheme for $platform ($(elapsed))" >> "$summary"
}

# Seconds since the last call, for the job summary.
mark=$SECONDS
elapsed() {
  local took=$((SECONDS - mark))
  mark=$SECONDS
  echo "$((took / 60))m $((took % 60))s"
}
build Orbit 'iOS Simulator'
build OrbitWatch 'watchOS Simulator'

ios_app="$derived/Build/Products/Debug-iphonesimulator/Orbit.app"
watch_app="$derived/Build/Products/Debug-watchsimulator/OrbitWatch.app"
[[ -d "$ios_app/Watch/OrbitWatch.app" ]] || { echo 'The iOS app does not embed the Watch app'; exit 1; }

xcrun simctl help > "$RUNNER_TEMP/simulator-logs/simctl-help.txt" 2>&1 || true
for command in $(grep -oiE '^ +[a-z_-]*(fold|posture|hinge|state)[a-z_-]*' "$RUNNER_TEMP/simulator-logs/simctl-help.txt" | tr -d ' '); do
  xcrun simctl help "$command" > "$RUNNER_TEMP/simulator-logs/simctl-help-$command.txt" 2>&1 || true
done
xcrun simctl list devicetypes -j > "$RUNNER_TEMP/simulator-logs/devicetypes.json"
xcrun simctl list runtimes -j > "$RUNNER_TEMP/simulator-logs/runtimes.json"
python3 "$here/simulators.py" "$RUNNER_TEMP/simulator-logs/devicetypes.json" \
  "$RUNNER_TEMP/simulator-logs/runtimes.json" > "$RUNNER_TEMP/simulator-logs/devices.txt"
devices=()
while IFS= read -r device; do
  [[ -z "$device" ]] || devices+=("$device")
done < "$RUNNER_TEMP/simulator-logs/devices.txt"
(( ${#devices[@]} )) || { echo 'No simulator to screenshot'; exit 1; }
{
  echo '### Simulators'
  printf -- '- %s\n' "${devices[@]}"
  echo '### iPhone Duo device types in this Xcode'
  jq -r '.devicetypes[] | select(.name | test("Duo|Fold"; "i")) | "- \(.name) (\(.identifier))"' \
    "$RUNNER_TEMP/simulator-logs/devicetypes.json"
} >> "$summary"

# A multi-display device (iPhone Duo: inner and outer screen) needs --display; the error lists them. The simulator
# can't unfold, so the inner display (`LCD-1`) is always black: only the others are captured. The first capture of
# a device finds its displays; later ones reuse them.
displays=()
capture() {
  local udid=$1 file=$2 message display label entry
  if (( ${#displays[@]} )); then
    for entry in "${displays[@]}"; do
      xcrun simctl io "$udid" screenshot --type=png "--display=${entry%% *}" "$file-${entry#* }.png" >/dev/null
    done
    return
  fi
  if message=$(xcrun simctl io "$udid" screenshot --type=png "$file.png" 2>&1); then
    return
  fi
  grep -q -- '--display=' <<< "$message" || { echo "$message"; return 1; }
  while read -r display label; do
    [[ "$label" == *-1 ]] || displays+=("$display $label")
  done < <(sed -nE 's/^ *--display=([0-9]+) +([A-Za-z0-9-]+).*/\1 \2/p' <<< "$message")
  (( ${#displays[@]} )) || { echo "No display to capture: $message"; return 1; }
  capture "$udid" "$file"
}

# Unit tests (OrbitTests) on the first iPhone simulator.
run_tests() {
  local type=$1 runtime=$2 udid
  udid=$(xcrun simctl create "Orbit tests" "$type" "$runtime")
  xcodebuild test -project Orbit.xcodeproj -scheme Orbit -destination "id=$udid" -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
    > "$RUNNER_TEMP/simulator-logs/tests.log" 2>&1 \
    || { grep -E 'error:|failed|recorded an issue|TEST FAILED' "$RUNNER_TEMP/simulator-logs/tests.log" | head -40; return 1; }
  grep -E 'Test run with|Executed [0-9]+ tests' "$RUNNER_TEMP/simulator-logs/tests.log" | tail -2 | sed 's/^/- /' >> "$summary"
  echo "- Unit tests ($(elapsed))" >> "$summary"
  xcrun simctl delete "$udid" || true
}

# Both apps run with sample data (-OrbitDemoData) so no permission prompt covers them. Orbit ships no
# mini-apps: -OrbitDemoMiniApps fills the store from docs/examples, and without it the empty state shows.
# -OrbitRoute opens a phone screen (see OrbitRoute in Orbit/Navigation.swift), -OrbitMiniApp a mini-app on the watch.
fixtures="$PWD/docs/examples"
launch() {
  local udid=$1 bundle=$2; shift 2
  xcrun simctl terminate "$udid" "$bundle" >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" "$bundle" -OrbitDemoData YES "$@" >/dev/null
}

# Launches the phone app and waits until it says its route is on screen (ScreenshotReadiness in
# Orbit/ContentView.swift writes tmp/orbit-ready in its data container) instead of a fixed wait.
ready_marker=''
open_route() {
  local udid=$1 waited=0; shift
  rm -f "$ready_marker"
  launch "$udid" dev.rudek.orbit "$@"
  until [[ -f "$ready_marker" ]]; do
    if (( waited >= ${READY_TIMEOUT_TENTHS:-200} )); then
      echo "No readiness marker after $((waited / 10))s: $*"
      break
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  sleep "${READY_SETTLE_SECONDS:-0.5}"
}

# Both designs (Settings › Design, -OrbitDesign e|f): home, the drawer, Apps, a mini-app window, Settings with the
# design and wallpaper pickers, and the prompt. In dark mode only home and a window, to check the night wallpapers.
shoot_designs() {
  local udid=$1 name=$2 appearance=$3 design route routes
  routes=(overview drawer apps miniapp/steps settings prompt)
  [[ "$appearance" == dark ]] && routes=(overview miniapp/steps)
  for design in e f; do
    for route in "${routes[@]}"; do
      open_route "$udid" -OrbitDemoMiniApps "$fixtures" -OrbitDesign "$design" -OrbitRoute "$route"
      capture "$udid" "$out/$name-$design-$appearance-${route//\//-}"
    done
  done
}

shoot() {
  local name=$1 type=$2 runtime=$3 app=$4 bundle=$5 udid route
  displays=()
  udid=$(xcrun simctl create "Orbit $name" "$type" "$runtime")
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl status_bar "$udid" override --time 9:41 >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$app"
  if [[ "$bundle" == dev.rudek.orbit ]]; then
    ready_marker="$(xcrun simctl get_app_container "$udid" "$bundle" data)/tmp/orbit-ready"
    open_route "$udid" -OrbitRoute overview
    capture "$udid" "$out/$name-empty"
    open_route "$udid" -OrbitDemoMiniApps "$fixtures" -OrbitRoute overview
    capture "$udid" "$out/$name"
    for route in miniapp/steps widgets/steps miniapp/sleep health widgets watch permissions ai executor logs; do
      open_route "$udid" -OrbitDemoMiniApps "$fixtures" -OrbitRoute "$route"
      capture "$udid" "$out/$name-${route//\//-}"
    done
    if [[ "$shoot_designs" == true ]]; then shoot_designs "$udid" "$name" light; fi
    xcrun simctl ui "$udid" appearance dark
    open_route "$udid" -OrbitDemoMiniApps "$fixtures" -OrbitRoute miniapp/steps
    capture "$udid" "$out/$name-dark"
    if [[ "$shoot_designs" == true ]]; then shoot_designs "$udid" "$name" dark; fi
  else
    launch "$udid" "$bundle"
    sleep "${SETTLE_SECONDS:-8}"
    capture "$udid" "$out/$name-empty"
    launch "$udid" "$bundle" -OrbitDemoMiniApps "$fixtures"
    sleep "${ROUTE_SECONDS:-7}"
    capture "$udid" "$out/$name"
    launch "$udid" "$bundle" -OrbitDemoMiniApps "$fixtures" -OrbitMiniApp steps
    sleep "${ROUTE_SECONDS:-7}"
    capture "$udid" "$out/$name-steps"
  fi
  xcrun simctl shutdown "$udid" || true
  echo "- Screenshots of $name ($(elapsed))" >> "$summary"
  echo "Captured $name"
}

for device in "${devices[@]}"; do
  IFS='|' read -r _ type runtime platform <<< "$device"
  if [[ "$platform" == iOS ]]; then
    run_tests "$type" "$runtime"
    break
  fi
done

for device in "${devices[@]}"; do
  IFS='|' read -r name type runtime platform <<< "$device"
  if [[ "$platform" == watchOS ]]; then
    shoot "$name" "$type" "$runtime" "$watch_app" dev.rudek.orbit.watchkitapp
  else
    shoot "$name" "$type" "$runtime" "$ios_app" dev.rudek.orbit
  fi
done
[[ "$shoot_designs" == true ]] || echo "- Both designs are captured on pull requests only" >> "$summary"
ls "$out"
