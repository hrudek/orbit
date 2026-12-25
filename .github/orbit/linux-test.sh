#!/usr/bin/env bash
# Builds Package.swift and runs its tests in the pinned Swift image, as the calling user
# (some tests rely on file permissions, which root ignores). Locally and in CI the same way.
set -euo pipefail
# Pulled from the public ECR mirror of the official image (same digest): Docker Hub pulls from
# GitHub runners failed with "authentication required" on 2026-12-16.
image="${SWIFT_IMAGE:-public.ecr.aws/docker/library/swift:6.4.3-noble@sha256:2bc2056cd84d930f86b8a292858f7696b0e469e95d06cd74f4a542666dd32222}"
root=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$root/.build/linux"
# A checkout gives every file a new date: compare contents, so a restored build only compiles what changed.
docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$root:/src" -w /src "$image" bash -c '
  set -euo pipefail
  swift --version
  swift build --build-tests --scratch-path .build/linux -Xswiftc -enable-incremental-file-hashing
  swift test --skip-build --scratch-path .build/linux
'
