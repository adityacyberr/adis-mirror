#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d "${TMPDIR:-/tmp}/adimirror-ui.XXXXXX")
trap 'rm -rf "$stage"' EXIT
screens="${1:-$stage/screens}"
mkdir -p "$screens"
bundle="$stage/Adi Mirror QA.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$bundle/Contents/"
/usr/bin/plutil -replace CFBundleIdentifier -string com.adityacyber.adimirror.uitest "$bundle/Contents/Info.plist"
cp Assets/{AppIcon.icns,MenuMirrorTemplate.pdf} "$bundle/Contents/Resources/"
sources=()
for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || sources+=("$f"); done
xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "${MIRROR_MODULE_CACHE:-$stage/modules}" -O \
  "${sources[@]}" Tests/InterfaceTests.swift -o "$bundle/Contents/MacOS/AdiMirror"
/usr/bin/codesign -fs - "$bundle"
"$bundle/Contents/MacOS/AdiMirror" "$screens"
