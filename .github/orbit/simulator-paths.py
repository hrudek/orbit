#!/usr/bin/env python3
"""Reads changed paths (one per line) on stdin and prints `true` if one needs the macOS simulator job."""
import sys

# Linux-only: the SwiftPM package and its runner.
LINUX_ONLY = {'Package.swift', '.github/orbit/linux-test.sh'}
# The simulator job itself.
SIMULATOR_FILES = {
    '.github/workflows/orbit-simulator.yml',
    '.github/orbit/select-xcode.sh',
    '.github/orbit/simulator.sh',
    '.github/orbit/simulators.py',
    '.github/orbit/simulator-paths.py',
}


def needs_simulator(path):
    if path.endswith('.md') or path in LINUX_ONLY:
        return False
    top, _, rest = path.partition('/')
    name = path.rpartition('/')[2]
    return (
        bool(rest) and (top == 'Shared' or top.startswith('Orbit'))
        or path == 'project.yml'
        or name == 'Info.plist' or name.endswith('.entitlements')
        or path in SIMULATOR_FILES
    )


def main():
    matches = [path for path in sys.stdin.read().splitlines() if needs_simulator(path.strip())]
    for path in matches[:20]:
        print(path, file=sys.stderr)
    print('true' if matches else 'false')


if __name__ == '__main__':
    main()
