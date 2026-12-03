#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d "${TMPDIR:-/tmp}/adimirror-build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Adi Mirror.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" Release
compiler=(xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "${MIRROR_MODULE_CACHE:-$stage/modules}")
if [[ ! -f Assets/AppIcon.icns || ! -f Assets/MenuMirrorTemplate.pdf || "${REBUILD_ICONS:-0}" == 1 ]]; then
    "${compiler[@]}" Scripts/MakeIcons.swift -o "$stage/make-icons"
    "$stage/make-icons" Assets
    /usr/bin/iconutil -c icns Assets/AppIcon.iconset -o Assets/AppIcon.icns
fi
"${compiler[@]}" -O -whole-module-optimization Sources/*.swift -o "$bundle/Contents/MacOS/AdiMirror"
cp Info.plist "$bundle/Contents/"
cp Assets/{AppIcon.icns,MenuMirrorTemplate.pdf} "$bundle/Contents/Resources/"
/usr/bin/plutil -lint "$bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none --options runtime --entitlements Mirror.entitlements "$bundle"
/usr/bin/codesign --verify --strict --verbose=2 "$bundle"
release="Release/Adi Mirror.app"
if [[ -e "$release" ]]; then mv "$release" "$stage/previous.app"; fi
if ! mv "$bundle" "$release"; then
    if [[ -e "$stage/previous.app" ]]; then mv "$stage/previous.app" "$release"; fi
    exit 1
fi
echo "$PWD/$release"
