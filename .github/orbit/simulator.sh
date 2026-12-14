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
# Ends the script well before the step and job limits, so a hang still leaves the log and the screenshots so far.
script_pid=$$
( sleep "${WATCHDOG_SECONDS:-2280}" >/dev/null 2>&1
  echo "::error::The simulator script ran ${WATCHDOG_SECONDS:-2280}s; stopping it. Its last step is above."
  pkill -TERM -P "$script_pid" 2>/dev/null
  kill -TERM "$script_pid" 2>/dev/null ) &
watchdog=$!
# Nothing may outlive the script with the step's output open: the watchdog's sleep, a background boot.
trap 'pkill -P "$watchdog" 2>/dev/null; kill "$watchdog" 2>/dev/null; pkill -P "$script_pid" 2>/dev/null; true' EXIT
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
  step "Built $scheme for $platform"
}

note() {
  echo "- $*" | tee -a "$summary"
}
# Notes a step with the time since the previous one, in the job summary and the log.
mark=$SECONDS
step() {
  local took=$((SECONDS - mark))
  mark=$SECONDS
  note "$1 ($((took / 60))m $((took % 60))s)"
}

# The face editor runs the complication's mini-app picker from the App Intents metadata of the watch widget
# extension: the intent, the entity and its query must all be extracted there.
check_intents() {
  local appex=$1 metadata type
  metadata=$(find "$appex" -type d -name Metadata.appintents | head -n 1)
  [[ -n "$metadata" ]] || { echo "No App Intents metadata in $(basename "$appex")"; return 1; }
  for type in SelectMiniAppIntent MiniAppEntity MiniAppQuery; do
    grep -rqa "$type" "$metadata" || { echo "$type is missing from the App Intents metadata of $(basename "$appex")"; return 1; }
  done
  echo "- $(basename "$appex") lists the mini-app picker (intent, entity, query)" >> "$summary"
}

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

# Booting takes minutes (the iPhone Duo above all), so it overlaps other work, but never more than one boot beside
# heavy work: three simulators booting next to the build starved the runner until it lost its connection. The
# first one (the test iPhone) boots during the build; each next one while the previous is screenshotted.
udids=()
booting=()
for device in "${devices[@]}"; do
  IFS='|' read -r name type runtime _ <<< "$device"
  udids+=("$(xcrun simctl create "Orbit $name" "$type" "$runtime")")
  booting+=(false)
done
boot_in_background() {
  local index=$1 name
  (( index < ${#udids[@]} )) || return 0
  [[ "${booting[$index]}" == false ]] || return 0
  booting[index]=true
  IFS='|' read -r name _ <<< "${devices[$index]}"
  { xcrun simctl boot "${udids[$index]}"; xcrun simctl bootstatus "${udids[$index]}" -b; } \
    > "$RUNNER_TEMP/simulator-logs/boot-$name.log" 2>&1 &
}
boot_in_background 0

step 'Created the simulators'
build Orbit 'iOS Simulator'
build OrbitWatch 'watchOS Simulator'

ios_app="$derived/Build/Products/Debug-iphonesimulator/Orbit.app"
watch_app="$derived/Build/Products/Debug-watchsimulator/OrbitWatch.app"
[[ -d "$ios_app/Watch/OrbitWatch.app" ]] || { echo 'The iOS app does not embed the Watch app'; exit 1; }
check_intents "$watch_app/PlugIns/OrbitWatchWidgets.appex"
check_intents "$ios_app/PlugIns/OrbitWidgets.appex"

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

# Unit tests (OrbitTests) on the first iPhone simulator, which is screenshotted afterwards.
run_tests() {
  local udid=$1
  echo "Waiting for the test simulator to boot"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  step "Test simulator booted"
  echo "Running the unit tests"
  xcodebuild test -project Orbit.xcodeproj -scheme Orbit -destination "id=$udid" -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
    > "$RUNNER_TEMP/simulator-logs/tests.log" 2>&1 \
    || { grep -E 'error:|failed|recorded an issue|TEST FAILED' "$RUNNER_TEMP/simulator-logs/tests.log" | head -40; return 1; }
  grep -E 'Test run with|Executed [0-9]+ tests' "$RUNNER_TEMP/simulator-logs/tests.log" | tail -2 | sed 's/^/- /' >> "$summary"
  step "Unit tests"
  # The screenshots start from a fresh install.
  xcrun simctl uninstall "$udid" dev.rudek.orbit || true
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
    if (( waited >= ${READY_TIMEOUT_TENTHS:-150} )); then
      echo "::warning::No readiness marker after $((waited / 10))s: $*"
      break
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  sleep "${READY_SETTLE_SECONDS:-0.5}"
}

# Both designs (Settings › Design, -OrbitDesign e|f): home, the drawer, Apps, a mini-app window, Settings with the
# design and wallpaper pickers, the prompt, and the chat answering a question. In dark mode only home, a window and the chat, to check the night wallpapers.
ask_route='ask?q=How%20many%20steps%20did%20I%20take%20today%3F'
shoot_designs() {
  local udid=$1 name=$2 appearance=$3 design route routes
  routes=(overview drawer apps miniapp/steps settings prompt)
  [[ "$appearance" == dark ]] && routes=(overview miniapp/steps)
  for design in e f; do
    for route in "${routes[@]}"; do
      open_route "$udid" -OrbitDemoMiniApps "$fixtures" -OrbitDesign "$design" -OrbitRoute "$route"
      capture "$udid" "$out/$name-$design-$appearance-${route//\//-}"
    done
    # The chat answering a question from the demo values (no network in demo mode).
    launch "$udid" dev.rudek.orbit -OrbitDemoMiniApps "$fixtures" -OrbitDesign "$design" -OrbitRoute "$ask_route"
    sleep "${ROUTE_SECONDS:-7}"
    capture "$udid" "$out/$name-$design-$appearance-ask"
  done
}

shoot() {
  local name=$1 udid=$2 app=$3 bundle=$4 route
  displays=()
  echo "Waiting for $name to boot"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  step "$name booted"
  xcrun simctl status_bar "$udid" override --time 9:41 >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$app"
  if [[ "$bundle" == dev.rudek.orbit ]]; then
    ready_marker="$(xcrun simctl get_app_container "$udid" "$bundle" data)/tmp/orbit-ready"
    open_route "$udid" -OrbitRoute overview
    capture "$udid" "$out/$name-empty"
    open_route "$udid" -OrbitDemoMiniApps "$fixtures" -OrbitRoute overview
    capture "$udid" "$out/$name"
    for route in miniapp/steps widgets/steps miniapp/sleep miniapp/water health widgets watch permissions ai executor logs; do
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
  step "Screenshots of $name"
  echo "Captured $name"
}

for index in "${!devices[@]}"; do
  IFS='|' read -r _ _ _ platform <<< "${devices[$index]}"
  if [[ "$platform" == iOS ]]; then
    run_tests "${udids[$index]}"
    break
  fi
done

for index in "${!devices[@]}"; do
  IFS='|' read -r name _ _ platform <<< "${devices[$index]}"
  boot_in_background "$index"
  boot_in_background $((index + 1))
  if [[ "$platform" == watchOS ]]; then
    shoot "$name" "${udids[$index]}" "$watch_app" dev.rudek.orbit.watchkitapp
  else
    shoot "$name" "${udids[$index]}" "$ios_app" dev.rudek.orbit
  fi
done
[[ "$shoot_designs" == true ]] || echo "- Both designs are captured on pull requests only" >> "$summary"
ls "$out"
