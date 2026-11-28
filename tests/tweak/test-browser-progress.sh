#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-browser-progress.XXXXXX")
trap 'rm -rf "$dir"' EXIT HUP INT TERM
./tests/tweak/prepare-logos.sh "$dir" AQBrowser
for endpoint in 0 1; do
  xcrun clang++ -I "$dir" -I Sources/AirQuickTweak \
    -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -std=c++17 -DAQ_TEST_NODE_ENDPOINT_UUID="$endpoint" -fobjc-arc -fblocks \
    -framework Foundation -framework CoreGraphics tests/tweak/AQBrowserProgressTests.mm -o "$dir/test-$endpoint"
  "$dir/test-$endpoint"
done
