#!/bin/bash
# Inspect the packaged app and exercise the picker without contacting Apple Notes.
set -euo pipefail
dir="$1"
codesign --verify --strict "$dir/拾页.app"
version=$(plutil -extract CFBundleShortVersionString raw "$dir/拾页.app/Contents/Info.plist")
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
unzip -q "$dir/Shiye-Source.zip" -d "$work"
cd "$work/Shiye"
test "$version" = "$(plutil -extract CFBundleShortVersionString raw Config/Mac.plist)"
grep -q 'selection' Sources/App/NotesBridge.swift
if [[ ! -e Sources/App/NotesPicker.swift ]]; then
    grep -q 'set pickedNotes to selection' Sources/App/NotesBridge.swift
    echo "$version selection-only"
    exit 0
fi
grep -q '浏览备忘录' Sources/App/Studio.swift
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" Sources/Core/Journal.swift Sources/Core/Importer.swift Sources/App/NotesBridge.swift Tests/Browser.swift -o "$work/browser"
"$work/browser" "$version"
