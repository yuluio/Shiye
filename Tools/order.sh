#!/bin/bash
# Reproduce the list vs preview mismatch in the shipped sources without opening Notes.
set -euo pipefail
dir="$1"
codesign --verify --strict "$dir/拾页.app"
version=$(plutil -extract CFBundleShortVersionString raw "$dir/拾页.app/Contents/Info.plist")
work=$(mktemp -d)
trap 'rm -r "$work"' EXIT
ditto -x -k "$dir/Shiye-Source.zip" "$work"
cd "$work/Shiye"
test "$version" = "$(plutil -extract CFBundleShortVersionString raw Config/Mac.plist)"
flags=()
if grep -q 'func setOrder' Sources/App/Desk.swift; then flags+=(-D NEW_ORDER); else flags+=(-D OLD_ORDER); fi
cat > "$work/Probe.swift" <<'SWIFT'
import Foundation
@main
struct Probe {
    @MainActor static func main() {
        #if NEW_ORDER
        let desk = Desk(defaults:nil)
        #else
        let desk = Desk()
        #endif
        desk.entries = ["2024.5.30","2023.5.12","2024.5.31"].map { Entry(title:$0,blocks:[]) }
        desk.selected = Set(desk.entries.map(\.id))
        #if NEW_ORDER
        desk.setOrder(JournalOrder(field:.diary,ascending:true))
        desk.focus = desk.entries.first!.id
        desk.setOrder(JournalOrder(field:.diary,ascending:false))
        precondition(desk.current?.id == desk.entries.first?.id)
        #else
        desk.sort()
        desk.focus = desk.entries.first!.id
        desk.ascending.toggle()
        desk.sort()
        #endif
        print("\(CommandLine.arguments[1]) first=\(desk.entries.first!.title) preview=\(desk.current!.title)")
    }
}
SWIFT
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" -D UI_TEST "${flags[@]}" Sources/Core/*.swift Sources/App/Desk.swift Sources/App/NotesBridge.swift "$work/Probe.swift" -o "$work/probe"
"$work/probe" "$version"
