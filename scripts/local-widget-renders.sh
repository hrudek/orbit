#!/usr/bin/env bash
# Renders every manifest in DIR (default docs/examples) for every widget family to PNG with OrbitWidgetRenders
# on the local iPhone Duo. Setup: README.md, "Local simulator on Linux".
# Usage: scripts/local-widget-renders.sh [DIR]   (PNGs in build/widget-renders, or OUT; logs in its logs/)
set -euo pipefail
# shellcheck source=scripts/lib/local-sim.sh
source "$(dirname "$(realpath "$0")")/lib/local-sim.sh"

input=docs/examples
case ${1:-} in
  -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
  -*) echo "Unknown argument: $1" >&2; exit 2 ;;
  ?*) input=${1%/} ;;
esac
(( $# <= 1 )) || { echo 'Give one directory at most' >&2; exit 2; }

local_sim_init widget-renders
case "$input" in /* | *..*) echo "Give a directory inside the repository: $input" >&2; exit 2 ;; esac
[[ -d "$input" ]] || { echo "No directory $input" >&2; exit 2; }
compgen -G "$input/*.json" >/dev/null || { echo "No manifests (*.json) in $input" >&2; exit 2; }
logs="$out/logs"
require_tools "$SIMBOX" "$X86SIM" "$XCODEGEN"

hold_sim_lock "$@"
report_lock_wait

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

start_device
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
