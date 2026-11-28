#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-stock-fallback.XXXXXX")
trap 'rm -rf "$dir"' EXIT HUP INT TERM
./tests/tweak/prepare-logos.sh "$dir" AQBrowser Tweak
xcrun clang++ -std=c++17 -fobjc-arc -fblocks -framework Foundation -framework CoreGraphics tests/tweak/AQNativeNodeTests.mm -o "$dir/native-node"
"$dir/native-node"
for test in AQBrowserTests AQOutgoingTests; do
  modes=1
  [ "$test" != AQOutgoingTests ] || modes="0 1"
  for mode in $modes; do
    for endpoint in 0 1; do
      xcrun clang++ -I "$dir" -I Sources/AirQuickTweak \
        -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -std=c++17 -DAQ_MODERN_INTEGRATION="$mode" -DAQ_TEST_NODE_ENDPOINT_UUID="$endpoint" -fobjc-arc -fblocks \
        -framework Foundation -framework CoreGraphics \
        "tests/tweak/$test.mm" -o "$dir/$test-$mode-$endpoint"
      "$dir/$test-$mode-$endpoint"
      echo "PASS $test modern=$mode endpoint=$endpoint"
    done
  done
done
