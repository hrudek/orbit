#!/usr/bin/env bash
# Runs the terminal's integration tests on Linux against a throwaway sshd on a free localhost port and a throwaway Rex
# server on its own socket, and prints the round trip they make. It needs docker, sshd and rex; it leaves ~/.ssh, a
# running Rex server and its sessions alone.
# Usage: scripts/local-terminal.sh [--no-build]
#   --no-build runs the tests as .github/orbit/linux-test.sh built them last.
set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."

build=true
case ${1:-} in
  '') ;;
  --no-build) build=false ;;
  -h|--help) sed -n '2,7p' "$0"; exit 0 ;;
  *) echo "Unknown argument: $1" >&2; exit 2 ;;
esac
sshd=$(command -v sshd || echo /usr/sbin/sshd)
for tool in docker rex python3 ssh-keygen "$sshd"; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done

# A Unix socket's path may have 107 bytes at most.
work=$(mktemp -d "${TMPDIR:-/tmp}/ot.XXXXXX")
mkdir -m 700 "$work"/{run,state,config,data,cache,home}
rex_env=(env -i "PATH=$PATH" "HOME=$work/home" SHELL=/bin/sh TERM=xterm-256color "XDG_RUNTIME_DIR=$work/run"
  "XDG_STATE_HOME=$work/state" "XDG_CONFIG_HOME=$work/config" "XDG_DATA_HOME=$work/data" "XDG_CACHE_HOME=$work/cache")
pids=()
# shellcheck disable=SC2329 # the trap calls it
finish() {
  local pid
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
  for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
  rm -rf "$work"
}
trap finish EXIT

port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
ssh-keygen -q -t ed25519 -N '' -f "$work/host"
# The device key: 32 random bytes, its public half as an authorized_keys line by way of an OpenSSH key file.
ssh-keygen -q -t ed25519 -N '' -C orbit-test -f "$work/client"
cat > "$work/sshd_config" <<EOF
Port $port
ListenAddress 127.0.0.1
HostKey $work/host
AuthorizedKeysFile $work/client.pub
PidFile none
StrictModes no
UsePAM no
PasswordAuthentication no
SetEnv XDG_RUNTIME_DIR=$work/run XDG_STATE_HOME=$work/state XDG_CONFIG_HOME=$work/config XDG_DATA_HOME=$work/data XDG_CACHE_HOME=$work/cache
EOF
"$sshd" -D -e -f "$work/sshd_config" 2> "$work/sshd.log" &
pids+=($!)
"${rex_env[@]}" rex server run > "$work/rex.log" 2>&1 &
pids+=($!)

ready() { [[ -S "$work/run/rex/server.sock" ]] && (: > "/dev/tcp/127.0.0.1/$port") 2>/dev/null; }
for _ in $(seq 100); do ! ready || break; sleep 0.1; done
ready || { echo 'sshd or Rex did not start:'; tail -n 20 "$work/sshd.log" "$work/rex.log"; exit 1; }

python3 - "$work" "$port" "$(id -un)" "$(ssh-keygen -lf "$work/host.pub" | cut -d' ' -f2)" <<'EOF'
import base64, json, struct, sys

work, port, user, fingerprint = sys.argv[1:]
lines = open(f"{work}/client").read().splitlines()
blob = base64.b64decode("".join(lines[1:-1]))


def field(data):
    size = struct.unpack(">I", data[:4])[0]
    return data[4:4 + size], data[4 + size:]


# openssh-key-v1: cipher, kdf, kdf options, count, public key, then the private part.
rest = blob[len(b"openssh-key-v1\0"):]
for _ in range(3):
    _, rest = field(rest)
_, rest = field(rest[4:])
private, _ = field(rest)
_, rest = field(private[8:])
_, rest = field(rest)
secret, _ = field(rest)
with open(f"{work}/host.json", "w") as out:
    json.dump({"port": int(port), "user": user, "hostFingerprint": fingerprint,
               "key": base64.b64encode(secret[:32]).decode()}, out)
EOF

# shellcheck disable=SC2016 # the literal text of that line
image=$(sed -n 's/^image="${SWIFT_IMAGE:-\(.*\)}"$/\1/p' .github/orbit/linux-test.sh)
mkdir -p .build/linux
steps='swift test --skip-build --scratch-path .build/linux --filter TerminalHostTests'
[[ "$build" == false ]] \
  || steps="swift build --build-tests --scratch-path .build/linux -Xswiftc -enable-incremental-file-hashing && $steps"
status=0
timeout 1500 docker run --rm --network host --user "$(id -u):$(id -g)" -e HOME=/tmp -e ORBIT_TERMINAL_HOST=/work/host.json \
  -v "$PWD:/src" -v "$work/host.json:/work/host.json:ro" -w /src "${SWIFT_IMAGE:-$image}" bash -c "$steps" \
  > "$work/test.log" 2>&1 || status=$?
grep -E '^demo: |error:|✘|Test run' "$work/test.log" | cut -c1-400 || true
(( status == 0 )) || { echo 'Failed. The last lines:'; tail -n 20 "$work/test.log" "$work/sshd.log" | cut -c1-300; }
exit "$status"
