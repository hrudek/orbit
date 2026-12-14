#!/usr/bin/env bash
# Smoke test on one iPhone simulator: the app (with the embedded Watch app and both widget extensions) builds,
# launches without crashing and renders home with sample data; one screenshot. Device testing goes through TestFlight.
set -euo pipefail
: "${RUNNER_TEMP:?}"
here=$(cd "$(dirname "$0")" && pwd)
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
derived="$RUNNER_TEMP/DerivedData"
out="$RUNNER_TEMP/screenshots"
logs="$RUNNER_TEMP/simulator-logs"
mkdir -p "$out" "$logs"
# Ends the script before the step and job limits, so a hang still leaves a readable log. Shutting the simulator
# down first releases whatever waits on it (xcodebuild, simctl).
script_pid=$$
stop_simulators() {
  xcrun simctl shutdown all >/dev/null 2>&1 || true
  pkill -KILL -x xcodebuild 2>/dev/null || true
}
# The watchdog's TERM trap ends its sleep too, so nothing outlives the script.
( trap 'kill "$sleeper" 2>/dev/null; exit 0' TERM
  sleep "${WATCHDOG_SECONDS:-1080}" >/dev/null 2>&1 &
  sleeper=$!
  wait "$sleeper" || exit 0
  echo "::error::The simulator script ran ${WATCHDOG_SECONDS:-1080}s; stopping it. Its last step is above."
  stop_simulators
  pkill -TERM -P "$script_pid" 2>/dev/null
  kill -TERM "$script_pid" 2>/dev/null ) &
watchdog=$!
# Runs under set -e: every command here must succeed, or the script fails after a good run.
finish() {
  local status=$?
  kill "$watchdog" 2>/dev/null || true
  (( status == 0 )) || stop_simulators
  return "$status"
}
trap finish EXIT

# Notes a step with the time since the previous one, in the job summary and the log.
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

bash "$here/prepare.sh"
cd "$here/../.."
python3 "$here/healthkit_types.py" \
  "$(xcrun --sdk iphonesimulator --show-sdk-path)/System/Library/Frameworks/HealthKit.framework/Headers" docs/data-bindings.json

# The newest iOS runtime with a plain iPhone (an iPhone Duo runtime may be newer and lack them).
runtimes=$(xcrun simctl list runtimes -j)
runtime=$(jq -r '[.runtimes[] | select(.isAvailable and .platform == "iOS")
  | select(any(.supportedDeviceTypes[]; .name | test("^iPhone [0-9]+( Pro)?$")))]
  | sort_by(.version | split(".") | map(tonumber)) | last | .identifier // empty' <<< "$runtimes")
[[ -n "$runtime" ]] || { echo 'No iOS runtime with an iPhone'; exit 1; }
type=$(jq -r --arg runtime "$runtime" '.runtimes[] | select(.identifier == $runtime)
  | [.supportedDeviceTypes[] | select(.name | test("^iPhone [0-9]+( Pro)?$"))] | last
  | "\(.identifier)|\(.name)"' <<< "$runtimes")
udid=$(xcrun simctl create 'Orbit iPhone' "${type%%|*}" "$runtime")
echo "- Simulator: ${type#*|}, $runtime" >> "$summary"

# One build for the simulator's own architecture. The Orbit scheme also builds the Watch app it embeds and the
# widget extensions of both. No index store: nothing reads it here.
xcodebuild build -project Orbit.xcodeproj -scheme Orbit -configuration Debug \
  -destination "id=$udid" -derivedDataPath "$derived" \
  COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
  > "$logs/build.log" 2>&1 \
  || { grep -E 'error:|BUILD FAILED' "$logs/build.log" | head -40; exit 1; }
step 'Built Orbit with the Watch app and widgets'

ios_app="$derived/Build/Products/Debug-iphonesimulator/Orbit.app"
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
check_intents "$ios_app/Watch/OrbitWatch.app/PlugIns/OrbitWatchWidgets.appex"
check_intents "$ios_app/PlugIns/OrbitWidgets.appex"

# Boots only after the build: this runner can't take a boot beside it.
xcrun simctl boot "$udid"
bounded 300 xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl status_bar "$udid" override --time 9:41 >/dev/null 2>&1 || true
bounded 300 xcrun simctl install "$udid" "$ios_app"
step 'Booted and installed'

# Sample data (-OrbitDemoData), so no permission prompt covers the app, and the example mini-apps. In demo mode
# ScreenshotReadiness (Orbit/ContentView.swift) writes tmp/orbit-ready once home is on screen.
bundle=dev.rudek.orbit
marker="$(xcrun simctl get_app_container "$udid" "$bundle" data)/tmp/orbit-ready"
rm -f "$marker"
# simctl prints `<bundle>: <pid>`; simulator apps run as processes of the host.
pid=$(bounded 120 xcrun simctl launch "$udid" "$bundle" \
  -OrbitDemoData YES -OrbitDemoMiniApps "$PWD/docs/examples" -OrbitRoute overview)
pid=${pid##*: }
waited=0
until [[ -f "$marker" ]]; do
  if (( waited >= 600 )) || ! kill -0 "$pid" 2>/dev/null; then
    echo '::error::The app did not render home within 60s, or quit'
    xcrun simctl spawn "$udid" log show --last 2m --style compact --predicate "process == 'Orbit'" \
      > "$logs/app.log" 2>&1 || true
    exit 1
  fi
  sleep 0.1
  waited=$((waited + 1))
done
# Still running a moment later: a crash right after the first frame fails the job too.
sleep 3
kill -0 "$pid" 2>/dev/null || { echo '::error::The app quit after launch'; exit 1; }
step 'Launched and rendered home'

bounded 90 xcrun simctl io "$udid" screenshot --type=png "$out/iphone.png" >/dev/null 2>&1 \
  || echo '::warning::No screenshot'
step 'Screenshot'
