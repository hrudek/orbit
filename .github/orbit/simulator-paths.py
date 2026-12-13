#!/usr/bin/env python3
"""Prints `true` if the changes since the merge base with BASE need the macOS simulator job."""
import re
import subprocess
import sys
from pathlib import Path

LINUX_ONLY = {'Package.swift', '.github/orbit/linux-test.sh'}
SIMULATOR_FILES = {
    '.github/workflows/orbit-simulator.yml',
    '.github/orbit/select-xcode.sh',
    '.github/orbit/simulator.sh',
    '.github/orbit/simulators.py',
    '.github/orbit/simulator-paths.py',
}


def changed_paths(base, repo='.'):
    # A rename counts as a delete and an add, so moving a file out of an app folder still matches.
    output = subprocess.check_output(
        ['git', 'diff', '-z', '--name-only', '--no-renames', f'{base}...HEAD'], cwd=repo)
    return [path for path in output.decode().split('\0') if path]


def project_paths(project_yml):
    """Files outside the app folders that project.yml builds in, such as docs bundled as resources."""
    return set(re.findall(r'^\s*- path: (\S+)\s*$', project_yml, re.M))


def needs_simulator(path, project=frozenset()):
    if path in project:
        return True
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
    project = project_paths(Path('project.yml').read_text())
    matches = [path for path in changed_paths(sys.argv[1]) if needs_simulator(path, project)]
    for path in matches[:20]:
        print(path, file=sys.stderr)
    print('true' if matches else 'false')


if __name__ == '__main__':
    main()
