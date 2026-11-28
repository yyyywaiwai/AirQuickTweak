#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-item-cache.XXXXXX")
trap 'rm -rf "$dir"' EXIT HUP INT TERM
./tests/tweak/prepare-logos.sh "$dir" AQModernSelection
xcrun clang++ -I "$dir" -I Sources/AirQuickTweak \
    -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -std=c++17 -fobjc-arc -fblocks -framework Foundation \
  tests/tweak/AQModernItemCacheTests.mm -o "$dir/cache-test"
"$dir/cache-test"
echo 'PASS modern item request session cache'
