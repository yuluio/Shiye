#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p tmp/build
sdk=$(xcrun --sdk macosx --show-sdk-path)
support="$sdk/System/iOSSupport"
swiftc -swift-version 5 -target "$(uname -m)-apple-ios17.0-macabi" -sdk "$sdk" \
    -Fsystem "$support/System/Library/Frameworks" -I "$support/usr/include" \
    -L "$support/usr/lib" -module-name ShiyeMobile Sources/Core/*.swift Sources/App/*.swift \
    -o tmp/build/ShiyeMobile
test -x tmp/build/ShiyeMobile
echo CATALYST_BUILD_OK
