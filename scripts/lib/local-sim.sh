# shellcheck shell=bash
# Shared by scripts/local-simulator.sh, local-widget-renders.sh and local-extended.sh: tool paths, the checkout's
# DerivedData, the simulator lock and the device. Setup: README.md, "Local simulator on Linux".

SIMBOX=${SIMBOX:-$(command -v simbox || echo "$HOME/code/simbox/.venv/bin/simbox")}
# On Linux, sweetpad (x86sim's Swift Build) prefers a swiftly toolchain of its pinned version over the one x86sim
# installed; on Arch that one can lack libraries. Point it at an empty folder, so x86sim's is used (as in ios-sim).
export SWIFTLY_HOME_DIR=${X86SIM_SWIFTLY_HOME_DIR:-$HOME/.local/share/x86sim-dev/no-swiftly}
X86SIM=${X86SIM:-$HOME/.local/share/simbox/engine/x86sim/current/x86sim.AppImage}
# The machine's shared devices, used by every iOS project (ios-sim in the dotfiles uses the same ones).
DEVICE=${DEVICE:-iphone-duo}
XCODEGEN=${XCODEGEN:-$(command -v xcodegen || echo "$HOME/.local/share/omarchy-apple-dev/xcodegen/current/xcodegen")}
# The machine-wide simulator lock, shared with ios-sim, so jobs of different projects take turns.
lock=${ORBIT_SIM_LOCK:-${IOS_SIM_LOCK:-$HOME/.cache/ios-sim.lock}}

# Sets out (OUT, default build/$1), script and DERIVED, the DerivedData of this checkout, and moves to the
# repository root. Worktrees get their own DerivedData, so they do not overwrite each other's builds.
local_sim_init() {
  out=$(realpath -m "${OUT:-$(dirname "$0")/../build/$1}")
  script=$(realpath "$0")
  cd "$(dirname "$script")/.." || exit
  DERIVED=${DERIVED:-$HOME/.cache/orbit-derived/$(sha256sum <<< "$PWD" | cut -c1-12)}
}

require_tools() {
  local tool
  for tool in "$@"; do
    [[ -x "$tool" ]] || { echo "Missing $tool (see README.md, Local simulator on Linux)" >&2; exit 1; }
  done
}

# Prints "PID: command" of a process that holds the simulator lock, or nothing when none can be read. /proc/locks is no
# help: it names the process that took the lock, which can be gone while a child still holds it.
sim_lock_holder() {
  local fd pid command
  while IFS= read -r fd; do
    pid=${fd#/proc/}
    pid=${pid%%/*}
    grep -qs '^lock:.*FLOCK' "/proc/$pid/fdinfo/${fd##*/}" || continue
    command=$(tr '\0\n' '  ' 2>/dev/null < "/proc/$pid/cmdline" | cut -c1-200) || continue
    [[ -n "$command" ]] || continue
    echo "$pid: ${command% }"
    return
  done < <(find -L /proc/[0-9]*/fd -maxdepth 1 -samefile "$lock" 2>/dev/null | sort -t / -k 3n)
}

# Runs the script again with its arguments under the simulator lock, unless this run holds it already. Builds and
# simulators share the machine's memory with the other local jobs, so they take turns. flock -o keeps the lock out
# of the processes the script starts, so a device that stays booted does not hold it.
hold_sim_lock() {
  local status=0 holder
  if [[ -z "${ORBIT_SIM_LOCKED_SINCE:-}" ]]; then
    mkdir -p "$(dirname "$lock")"
    if ! flock -n "$lock" true; then
      holder=$(sim_lock_holder || true)
      echo "Waiting for another simulator job ($lock)${holder:+, held by PID $holder}"
    fi
    OUT=$out ORBIT_SIM_LOCKED_SINCE=$(date +%s) flock -o -w 2700 -E 75 "$lock" bash "$script" "$@" || status=$?
    (( status != 75 )) || echo "Another simulator job still holds $lock after 45 minutes" >&2
    exit "$status"
  fi
  mark=$SECONDS
}

# Prints how long this run waited for the simulator lock, when it waited; once, so a nested script stays quiet.
report_lock_wait() {
  [[ -z "${ORBIT_SIM_LOCK_REPORTED:-}" ]] || return 0
  export ORBIT_SIM_LOCK_REPORTED=1
  local waited=$(($(date +%s) - ORBIT_SIM_LOCKED_SINCE))
  (( waited < 2 )) || echo "- Took the simulator lock ($((waited / 60))m $((waited % 60))s)"
}

# Prints $1 with the time since the last step.
step() {
  local took=$((SECONDS - mark))
  mark=$SECONDS
  echo "- $1 ($((took / 60))m $((took % 60))s)"
}

# The state of device $1 (default DEVICE), empty when it does not exist.
device_state() {
  timeout 120 "$SIMBOX" native devices --json | jq -r --arg name "${1:-$DEVICE}" '.[] | select(.name == $name) | .state'
}

# Creates device $1 (default DEVICE) from preset $2 (default iphone-duo) when missing and boots it; a running device
# is used as it is. x86sim refuses a boot while the host is busy (load, memory): --wait-slot waits for it instead.
start_device() {
  local name=${1:-$DEVICE} preset=${2:-iphone-duo} state
  state=$(device_state "$name")
  if [[ -z "$state" ]]; then
    timeout 600 "$SIMBOX" native create "$name" --preset "$preset" --gpu auto
    state=$(device_state "$name")
  fi
  [[ "$state" == running ]] || timeout 1900 "$SIMBOX" native boot "$name" --timeout 1500 --wait-slot 300 \
    || { echo "Could not boot $name: see the error above"; exit 1; }
}
