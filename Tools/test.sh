#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/build tmp/pdfs
sed -n '/static let catalogScript = /,/end run/p' Sources/App/NotesBridge.swift | sed '1d' >tmp/build/catalog.applescript
sed -n '/static let script = /,/end run/p' Sources/App/NotesBridge.swift | sed '1d' >tmp/build/notes.applescript
osacompile -o tmp/build/catalog.scpt tmp/build/catalog.applescript
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" Sources/Core/Journal.swift Sources/Core/Importer.swift Sources/App/NotesBridge.swift Tests/Browser.swift -o tmp/build/browser
tmp/build/browser "$(plutil -extract CFBundleShortVersionString raw Config/Mac.plist)"
osacompile -o tmp/build/notes.scpt tmp/build/notes.applescript
swiftc -swift-version 5 -D INTENT_CHECK -target "$(uname -m)-apple-macos14" -typecheck Sources/Core/*.swift Sources/App/*.swift
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" Sources/Core/*.swift Sources/App/NotesBridge.swift Tests/Checks.swift -o tmp/build/checks
tmp/build/checks "$@"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" Sources/Core/*.swift Sources/App/Desk.swift Sources/App/NotesBridge.swift Tests/Ordering.swift -o tmp/build/ordering
tmp/build/ordering
