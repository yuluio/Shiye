#!/bin/bash
set -euo pipefail
app="$1"
if [[ ! -e "$app" ]]; then echo ABSENT; exit 1; fi
test -x "$app/Contents/MacOS/Shiye"
test -s "$app/Contents/Resources/Shiye.icns"
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.shiye.DiaryExport
codesign --verify --strict "$app"
echo APP_OK
