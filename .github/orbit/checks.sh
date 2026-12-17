#!/usr/bin/env bash
set -euo pipefail
python3 -m unittest discover -s .github/orbit/tests -v
node scripts/generate-bindings.mjs --check
node scripts/generate-icons.mjs --check
node integrations/executor-orbit/scripts/sync-schema.mjs --check
python3 .github/orbit/check_app_links.py
python3 .github/orbit/check_test_sources.py
for script in .github/orbit/*.sh scripts/*.sh scripts/lib/*.sh; do bash -n "$script"; done
shellcheck -x -P .github/orbit .github/orbit/*.sh scripts/*.sh scripts/lib/*.sh
go run github.com/rhysd/actionlint/cmd/actionlint@v1.7.11 -color -ignore SC2016 -ignore SC2129 .github/workflows/orbit-*.yml
