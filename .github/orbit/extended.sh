#!/usr/bin/env bash
# Extended simulator tests after merges to main and nightly (orbit-extended.yml); they block nothing. Each workflow
# step runs one phase, so a failure names its step and the later phases still run:
#   build  creates the simulators (simulators.py) and builds Orbit once, with the Watch app and widgets embedded
#   test   runs the Apple-only unit tests (scheme OrbitTests: HealthKit, EventKit, ... mappings)
#   phone  home in design E and F on the iPhone Duo (the newest iPhone when this Xcode has no Duo)
#   watch  the embedded Watch app on an Apple Watch simulator, one screenshot
# One simulator at a time: this runner can't take a boot beside a build or a second running simulator.
set -euo pipefail
: "${RUNNER_TEMP:?}"
here=$(cd "$(dirname "$0")" && pwd)
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
derived="$RUNNER_TEMP/DerivedData"
out="$RUNNER_TEMP/screenshots"
logs="$RUNNER_TEMP/simulator-logs"
devices="$RUNNER_TEMP/extended-devices.txt"
ios_app="$derived/Build/Products/Debug-iphonesimulator/Orbit.app"
fixtures="$here/../../docs/examples"
unsigned=(COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='')
mkdir -p "$out" "$logs"
cd "$here/../.."

mark=$SECONDS
step() {
  local took=$((SECONDS - mark))
  mark=$SECONDS
  echo "- $1 ($((took / 60))m $((took % 60))s)" | tee -a "$summary"
}
# Runs a command for at most $1 seconds (macOS has no `timeout`); exit status 142 when it ran out.
bounded() {
  perl -e 'alarm shift; exec @ARGV' "$@"
}
# The udid of a simulator the build phase created: phone, watch.
udid() {
  awk -F'|' -v name="$1" '$1 == name { print $2 }' "$devices" 2>/dev/null
}
boot() {
  xcrun simctl boot "$1" 2>/dev/null || true
  bounded 300 xcrun simctl bootstatus "$1" -b >/dev/null
  xcrun simctl status_bar "$1" override --time 9:41 >/dev/null 2>&1 || true
}
app_log() {
  xcrun simctl spawn "$1" log show --last 3m --style compact --predicate "process BEGINSWITH 'Orbit'" \
    > "$logs/$2.log" 2>&1 || true
}

# The iPhone Duo has an inner and an outer display and needs --display; the error lists them. The simulator can't
# unfold, so the inner one (`LCD-1`) stays black: only the others are captured.
capture() {
  local udid=$1 file=$2 message display label status=0 found=0
  message=$(bounded 90 xcrun simctl io "$udid" screenshot --type=png "$file.png" 2>&1) || status=$?
  (( status != 0 )) || return 0
  if (( status != 142 )) && grep -q -- '--display=' <<< "$message"; then
    while read -r display label; do
      [[ "$label" == *-1 ]] && continue
      found=1
      bounded 90 xcrun simctl io "$udid" screenshot --type=png "--display=$display" "$file-$label.png" >/dev/null 2>&1 \
        || echo "::warning::No screenshot $(basename "$file")-$label"
    done < <(sed -nE 's/^ *--display=([0-9]+) +([A-Za-z0-9-]+).*/\1 \2/p' <<< "$message")
    (( found )) || echo "::warning::No display to capture: $message"
  else
    bounded 90 xcrun simctl io "$udid" screenshot --type=png "$file.png" >/dev/null 2>&1 \
      || echo "::warning::No screenshot $(basename "$file")"
  fi
}

build() {
  bash "$here/prepare.sh"
  python3 "$here/healthkit_types.py" \
    "$(xcrun --sdk iphonesimulator --show-sdk-path)/System/Library/Frameworks/HealthKit.framework/Headers" \
    docs/data-bindings.json
  xcrun simctl list devicetypes -j > "$logs/devicetypes.json"
  xcrun simctl list runtimes -j > "$logs/runtimes.json"
  local chosen name type runtime phone=''
  chosen=$(python3 "$here/simulators.py" "$logs/devicetypes.json" "$logs/runtimes.json")
  : > "$devices"
  while IFS='|' read -r name type runtime _; do
    [[ -n "$name" ]] || continue
    # The Duo, when this Xcode has one, stands in for the plain iPhone.
    if [[ "$name" == iphone-duo || ( "$name" == iphone && "$chosen" != *iphone-duo* ) ]]; then
      phone=$(xcrun simctl create "Orbit $name" "$type" "$runtime")
      echo "phone|$phone|$name" >> "$devices"
      echo "- Phone: $type, $runtime" >> "$summary"
    elif [[ "$name" == watch ]]; then
      echo "watch|$(xcrun simctl create 'Orbit watch' "$type" "$runtime")" >> "$devices"
      echo "- Watch: $type, $runtime" >> "$summary"
    fi
  done <<< "$chosen"
  [[ -n "$phone" ]] || { echo '::error::No iOS simulator'; exit 1; }
  [[ "$chosen" == *iphone-duo* ]] || echo '::warning::This Xcode has no iPhone Duo; the newest iPhone stands in'

  # One build for the phone's own architecture; the Orbit scheme also builds the Watch app it embeds.
  xcodebuild build -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
    -destination "id=$phone" -derivedDataPath "$derived" "${unsigned[@]}" \
    > "$logs/build.log" 2>&1 \
    || { grep -E 'error:|BUILD FAILED' "$logs/build.log" | head -40; exit 1; }
  [[ -d "$ios_app/Watch/OrbitWatch.app" ]] || { echo '::error::The iOS app does not embed the Watch app'; exit 1; }
  step 'Built Orbit with the Watch app and widgets'
}

unit_tests() {
  local phone
  phone=$(udid phone)
  boot "$phone"
  step 'Phone booted'
  xcodebuild test -project Orbit.xcodeproj -scheme OrbitTests -configuration Debug \
    -destination "id=$phone" -derivedDataPath "$derived" "${unsigned[@]}" \
    > "$logs/tests.log" 2>&1 \
    || { grep -E 'error:|failed|recorded an issue|TEST FAILED' "$logs/tests.log" | head -40; exit 1; }
  grep -E 'Test run with|Executed [0-9]+ tests' "$logs/tests.log" | tail -2 | sed 's/^/- /' >> "$summary"
  step 'Apple-only unit tests (HealthKitTests, PermissionMappingTests)'
}

# Home in both designs with sample data. In demo mode ScreenshotReadiness (Orbit/ContentView.swift) writes
# tmp/orbit-ready once the route is on screen.
phone_designs() {
  local phone name bundle=dev.rudek.orbit marker letter design pid waited
  phone=$(udid phone)
  name=$(awk -F'|' '$1 == "phone" { print $3 }' "$devices")
  boot "$phone"
  bounded 300 xcrun simctl install "$phone" "$ios_app"
  step "Installed on the $name"
  marker="$(xcrun simctl get_app_container "$phone" "$bundle" data)/tmp/orbit-ready"
  for letter in E F; do
    design=$(tr EF ef <<< "$letter")
    rm -f "$marker"
    xcrun simctl terminate "$phone" "$bundle" >/dev/null 2>&1 || true
    pid=$(bounded 120 xcrun simctl launch "$phone" "$bundle" -OrbitDemoData YES -OrbitDemoMiniApps "$fixtures" \
      -OrbitDesign "$design" -OrbitRoute overview)
    pid=${pid##*: }
    waited=0
    until [[ -f "$marker" ]]; do
      if (( waited >= 600 )) || ! kill -0 "$pid" 2>/dev/null; then
        echo "::error::Design $letter: the app did not render home within 60s, or quit"
        app_log "$phone" "app-$design"
        exit 1
      fi
      sleep 0.1
      waited=$((waited + 1))
    done
    sleep 1
    kill -0 "$pid" 2>/dev/null || { echo "::error::Design $letter: the app quit after launch"; exit 1; }
    capture "$phone" "$out/$name-home-$design"
    step "Home in design $letter on the $name"
  done
  xcrun simctl shutdown "$phone" >/dev/null 2>&1 || true
}

watch_app() {
  local watch_udid bundle=dev.rudek.orbit.watchkitapp pid
  watch_udid=$(udid watch)
  [[ -n "$watch_udid" ]] || { echo '::error::This Xcode has no Apple Watch simulator'; exit 1; }
  boot "$watch_udid"
  bounded 300 xcrun simctl install "$watch_udid" "$ios_app/Watch/OrbitWatch.app"
  step 'Watch booted, app installed'
  pid=$(bounded 120 xcrun simctl launch "$watch_udid" "$bundle" -OrbitDemoData YES -OrbitDemoMiniApps "$fixtures")
  pid=${pid##*: }
  sleep "${SETTLE_SECONDS:-10}"
  kill -0 "$pid" 2>/dev/null || { echo '::error::The Watch app quit after launch'; app_log "$watch_udid" watch; exit 1; }
  capture "$watch_udid" "$out/watch"
  step 'Watch app launched, screenshot'
}

case "${1:-}" in
  build) build ;;
  test) unit_tests ;;
  phone) phone_designs ;;
  watch) watch_app ;;
  *) echo "usage: $0 build|test|phone|watch"; exit 2 ;;
esac
