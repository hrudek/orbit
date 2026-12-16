#!/usr/bin/env bash
# Renders every manifest in a directory (default docs/examples) for every widget family to PNG with the app's
# widget renderer on an iOS simulator (OrbitWidgetRenders/WidgetRenderTests.swift).
set -euo pipefail
: "${RUNNER_TEMP:?}"
here=$(cd "$(dirname "$0")" && pwd)
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
input=${1:-docs/examples}
derived="$RUNNER_TEMP/DerivedData"
out="$RUNNER_TEMP/widget-renders"
logs="$RUNNER_TEMP/simulator-logs"
families=(systemSmall systemMedium systemLarge accessoryCircular accessoryRectangular accessoryInline)
mkdir -p "$out" "$logs"
cd "$here/../.."

case "$input" in /* | *..*) echo "::error::Give a directory inside the repository: $input"; exit 2 ;; esac
[[ -d "$input" ]] || { echo "::error::No directory $input"; exit 2; }

bash "$here/prepare.sh"
xcrun simctl list devicetypes -j > "$logs/devicetypes.json"
xcrun simctl list runtimes -j > "$logs/runtimes.json"
IFS='|' read -r _ type runtime _ < <(python3 "$here/simulators.py" "$logs/devicetypes.json" "$logs/runtimes.json" | grep '^iphone|')
[[ -n "${type:-}" ]] || { echo '::error::No iOS simulator'; exit 1; }
phone=$(xcrun simctl create 'Orbit renders' "$type" "$runtime")
trap 'xcrun simctl delete "$phone" >/dev/null 2>&1 || true' EXIT

export TEST_RUNNER_ORBIT_RENDER_INPUT="$PWD/$input"
export TEST_RUNNER_ORBIT_RENDER_OUTPUT="$out"
xcodebuild test -project Orbit.xcodeproj -scheme OrbitWidgetRenders -configuration Debug \
  -destination "id=$phone" -derivedDataPath "$derived" \
  COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
  > "$logs/widget-renders.log" 2>&1 \
  || { grep -E 'error:|failed|recorded an issue|TEST FAILED' "$logs/widget-renders.log" | head -40; exit 1; }

{
  echo "### Widget renders of \`$input\`"
  echo
  echo "PNGs at @3x with docs/fixtures/sample-data.json, and \`contact-sheet.png\` (\`contact-sheet-2.png\` and on for more than four manifests), in the artifact \`widget-renders\`. Lock Screen families in the vibrant mode, \`-fullColor\` PNGs keep the colors:"
  echo "\`gh run download ${GITHUB_RUN_ID:-<run id>} -n widget-renders\`"
  echo
  printf '| Manifest |'; printf ' %s |' "${families[@]}"; echo
  printf '|---|'; printf -- '---|%.0s' "${families[@]}"; echo
  for small in "$out"/*-systemSmall.png; do
    name=$(basename "$small" -systemSmall.png)
    printf '| %s |' "$name"
    for family in "${families[@]}"; do
      [[ -f "$out/$name-$family.png" ]] && printf ' yes |' || printf ' missing |'
    done
    echo
  done
} >> "$summary"
