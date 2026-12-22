#!/bin/bash
# MacNinja dev launcher — the single command for the rapid-iteration loop.
#
#   ./scripts/dev.sh            # initial incremental build + launch, then watch:
#                               # rebuild (arm64-only, signing off) + relaunch on save
#   ./scripts/dev.sh --once     # build + launch once, no watching
#   ./scripts/dev.sh --no-launch  # build only (CI-style check)
#
# The flag set is pinned on purpose (ARCHS=arm64 ONLY_ACTIVE_ARCH=YES
# CODE_SIGNING_ALLOWED=NO, derived data in ./build): mixing flag sets between
# invocations invalidates the build graph and forces full rebuilds — that,
# plus universal-arch defaults and xcodegen churn, was most of the old pain.
# Regeneration only happens when project.yml is newer than the project.
# For pure-UI iteration prefer Xcode previews (zero build): open this
# project in Xcode, resume previews in PureMac/Previews/PreviewFixtures.swift.
# Details: docs/DEV-WORKFLOW.md
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 scripts/dev-watch.py "$@"
