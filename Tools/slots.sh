#!/bin/bash
# Compare the packaged source and app version against six mismatched attachment IDs.
set -euo pipefail
dir="$1"
app="$dir/拾页.app"
codesign --verify --strict "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
work="$(mktemp -d)"
trap 'rm -r "$work"' EXIT
unzip -q "$dir/Shiye-Source.zip" -d "$work"
cd "$work/Shiye"
test "$version" = "$(plutil -extract CFBundleShortVersionString raw Config/Mac.plist)"
(
  cat Sources/Core/Journal.swift Sources/Core/Importer.swift
  cat <<'SWIFT'
let items: [Importer.Attachment] = (1...6).map { i in
    .init(cid: "file-\(i)", block: .media(Medium(file: URL(fileURLWithPath: "/test/\(i).jpg"))))
}
let body = (1...6).map { "<p>图\($0)</p><object type='public.jpeg' data='cid:slot-\($0)'></object>" }.joined()
let entry = Importer.apple(title:"模拟日记",html:body+"<p>结束</p>",attachments:items)
let inline = items.indices.filter { i in
    let pos = 2*i
    return pos+1 < entry.blocks.count && entry.blocks[pos] == .text("图\(i+1)") && entry.blocks[pos+1] == items[i].block
}.count
print("inline=\(inline)/6 warnings=\(entry.warnings.count)")
SWIFT
) > "$work/probe.swift"
result=$(swift "$work/probe.swift")
echo "$version $result"
