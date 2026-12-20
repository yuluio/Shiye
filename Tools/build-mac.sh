#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/build output
# Update the single installed project copy instead of creating a parallel build.
shopt -s nullglob
apps=()
for candidate in output/拾页.app output/*/拾页.app; do
    if [[ -L "$candidate" || -L "$(dirname "$candidate")" ]]; then
        echo "拒绝替换链接：$candidate" >&2; exit 1
    fi
    if [[ -e "$candidate" ]]; then apps+=("$candidate"); fi
done
if (( ${#apps[@]} > 1 )); then
    echo "发现多份拾页，请先归档旧版。" >&2; exit 1
fi
dest="${apps[0]:-output/拾页.app}"
if [[ -e "$dest" ]]; then
    test "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" = local.shiye.DiaryExport
    codesign --verify --strict "$dest"
fi
work="$(mktemp -d "$PWD/output/.build.XXXXXX")"
cleanup() {
    if [[ -d "$work/previous" && ! -e "$dest" ]]; then
        mv "$work/previous" "$dest" || return 1
    fi
    rm -rf "$work"
}
trap cleanup EXIT
app="$work/拾页.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift Tools/Icon.swift
iconutil -c icns tmp/build/Shiye.iconset -o "$app/Contents/Resources/Shiye.icns"
cp Config/Mac.plist "$app/Contents/Info.plist"
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14" -O -whole-module-optimization -module-name Shiye Sources/Core/*.swift Sources/App/*.swift -o "$app/Contents/MacOS/Shiye"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ -d "$dest" ]]; then mv "$dest" "$work/previous"; fi
mv "$app" "$dest"
echo "MAC_BUILD_OK"
