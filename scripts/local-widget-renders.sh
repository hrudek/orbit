#!/usr/bin/env bash
# Linux counterpart of .github/orbit/widget-renders.sh: renders every manifest in DIR (default docs/examples)
# for every widget family to PNG with OrbitWidgetRenders on the local iPhone Duo. Setup: README.md, "Local simulator on Linux".
# Usage: scripts/local-widget-renders.sh [DIR]   (PNGs in build/widget-renders, or OUT)
set -euo pipefail

input=docs/examples
case ${1:-} in
  -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
  -*) echo "Unknown argument: $1" >&2; exit 2 ;;
  ?*) input=${1%/} ;;
esac
(( $# <= 1 )) || { echo 'Give one directory at most' >&2; exit 2; }

SIMBOX=${SIMBOX:-$HOME/code/simbox/.venv/bin/simbox}
X86SIM=${X86SIM:-$HOME/.local/share/simbox/engine/x86sim/current/x86sim.AppImage}
DEVICE=${DEVICE:-orbit-duo}
XCODEGEN=${XCODEGEN:-$(command -v xcodegen || echo "$HOME/.local/share/omarchy-apple-dev/xcodegen/current/xcodegen")}
lock=${ORBIT_SIM_LOCK:-$HOME/.cache/orbit-sim.lock}

out=$(realpath -m "${OUT:-$(dirname "$0")/../build/widget-renders}")
script=$(realpath "$0")
cd "$(dirname "$script")/.."
DERIVED=${DERIVED:-$HOME/.cache/orbit-derived/$(sha256sum <<< "$PWD" | cut -c1-12)}
case "$input" in /* | *..*) echo "Give a directory inside the repository: $input" >&2; exit 2 ;; esac
[[ -d "$input" ]] || { echo "No directory $input" >&2; exit 2; }
compgen -G "$input/*.json" >/dev/null || { echo "No manifests (*.json) in $input" >&2; exit 2; }
logs="$out/logs"
for tool in "$SIMBOX" "$X86SIM" "$XCODEGEN"; do
  [[ -x "$tool" ]] || { echo "Missing $tool (see README.md, Local simulator on Linux)" >&2; exit 1; }
done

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

mark=$SECONDS
step() {
  local took=$((SECONDS - mark))
  mark=$SECONDS
  echo "- $1 ($((took / 60))m $((took % 60))s)"
}
waited=$(($(date +%s) - ORBIT_SIM_LOCKED_SINCE))
echo "- Took the simulator lock ($((waited / 60))m $((waited % 60))s)"

mkdir -p "$logs"
find "$out" -maxdepth 1 -name '*.png' -delete

timeout 120 "$XCODEGEN" generate --quiet
step 'Generated the Xcode project'

products="$DERIVED/Build/Products"
rm -f "$products"/OrbitWidgetRenders_*.xctestrun
timeout 1800 "$X86SIM" tool xcodebuild build-for-testing -project Orbit.xcodeproj -scheme OrbitWidgetRenders \
  -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" \
  COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
  > "$logs/build.log" 2>&1 \
  || { grep -E 'error:|BUILD FAILED' "$logs/build.log" | head -40 || true; echo "Build failed, log: $logs/build.log" >&2; exit 1; }
xctestrun=$(find "$products" -maxdepth 1 -name 'OrbitWidgetRenders_*.xctestrun' | head -n 1)
[[ -n "$xctestrun" ]] || { echo "No OrbitWidgetRenders .xctestrun in $products" >&2; exit 1; }
step 'Built OrbitWidgetRenders for testing'

# x86sim passes no environment through, so the paths go into a copy of the .xctestrun. The device sees the
# host's root under /Volumes/SystemRoot, and the test also needs the repository there for the fixture.
python3 - "$xctestrun" "$logs/OrbitWidgetRenders.xctestrun" "/Volumes/SystemRoot$PWD" "$input" "/Volumes/SystemRoot$out" <<'EOF'
import plistlib, sys
source, target, repo, directory, output = sys.argv[1:]
with open(source, 'rb') as file:
    run = plistlib.load(file)
for name, target_run in run.items():
    if not name.startswith('__'):
        target_run.setdefault('TestingEnvironmentVariables', {}).update(
            ORBIT_RENDER_REPO=repo, ORBIT_RENDER_INPUT=f'{repo}/{directory}', ORBIT_RENDER_OUTPUT=output)
with open(target, 'wb') as file:
    plistlib.dump(run, file)
EOF

device_state() {
  timeout 120 "$SIMBOX" native devices --json | jq -r --arg name "$DEVICE" '.[] | select(.name == $name) | .state'
}
state=$(device_state)
if [[ -z "$state" ]]; then
  timeout 600 "$SIMBOX" native create "$DEVICE" --preset iphone-duo --gpu auto
  state=$(device_state)
fi
if [[ "$state" != running ]]; then
  timeout 1600 "$SIMBOX" native boot "$DEVICE" --timeout 1500 >/dev/null
fi
step 'Booted the device'

rm -rf "$logs/test"
if ! timeout 1500 "$X86SIM" test "$DEVICE" --xctestrun "$logs/OrbitWidgetRenders.xctestrun" --products "$products" \
  --timeout 1200 --out "$logs/test" --junit "$logs/junit.xml" > "$logs/widget-renders.log" 2>&1; then
  grep -E 'error:|failed|recorded an issue|TEST FAILED' "$logs/widget-renders.log" | head -40 || tail -n 20 "$logs/widget-renders.log"
  echo "Rendering failed, log: $logs/widget-renders.log" >&2
  exit 1
fi
count=$(find "$out" -maxdepth 1 -name '*.png' | wc -l)
(( count > 0 )) || { echo "The test passed but wrote no PNG to $out" >&2; exit 1; }
step "Rendered $count PNGs"

echo
python3 .github/orbit/render-summary.py "$input" "$out"
