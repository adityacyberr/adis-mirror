#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d "${TMPDIR:-/tmp}/adimirror-test.XXXXXX")
trap 'rm -rf "$stage"' EXIT
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "${MIRROR_MODULE_CACHE:-$stage/modules}" -O \
    Sources/{Imaging,Preferences,Snaps,VictoryShutter}.swift Tests/CoreTests.swift -o "$stage/core-tests"
"$stage/core-tests" "$@"
