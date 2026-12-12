#!/usr/bin/env bash
# Orbit's Linux checks (orbit-checks.yml). Run from the repository root.
set -euo pipefail
python3 -m unittest discover -s .github/orbit/tests -v
for script in .github/orbit/*.sh; do bash -n "$script"; done
shellcheck -x -P .github/orbit .github/orbit/*.sh
go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.11 -color -ignore SC2016 -ignore SC2129 .github/workflows/orbit-*.yml
