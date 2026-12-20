#!/bin/bash
# Exercise the actual PDF exporter in a packaged release with three dated entries.
set -euo pipefail
dir="$1"
codesign --verify --strict "$dir/拾页.app"
version=$(plutil -extract CFBundleShortVersionString raw "$dir/拾页.app/Contents/Info.plist")
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
unzip -q "$dir/Shiye-Source.zip" -d "$work"
cd "$work/Shiye"
test "$(plutil -extract CFBundleShortVersionString raw Config/Mac.plist)" = "$version"
cat > "$work/Names.swift" <<'SWIFT'
import Foundation
import PDFKit

@main
struct Probe {
    static func main() async throws {
        let dates = ["2024.5.14", "2024.5.15", "2024.5.16"]
        let entries = dates.map { Entry(title:$0,blocks:[.text("日期命名测试")]) }
        let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        let result = try await Exporter.run(entries,settings:Settings(),in:root)
        let paths = try FileManager.default.contentsOfDirectory(at:result.folder,includingPropertiesForKeys:nil)
            .filter { $0.pathExtension == "pdf" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard paths.count == dates.count else { throw JournalError("Missing PDF") }
        for (file,date) in zip(paths,dates) {
            guard PDFDocument(url:file)?.string?.contains(date) == true else { throw JournalError("Wrong content") }
        }
        print(paths.map(\.lastPathComponent).joined(separator:", "))
    }
}
SWIFT
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" Sources/Core/*.swift "$work/Names.swift" -o "$work/names"
"$work/names"
