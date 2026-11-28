#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-p2p-lifecycle.XXXXXX")
trap 'rm -rf "$dir"' EXIT HUP INT TERM
./tests/tweak/prepare-logos.sh "$dir" AQLifecycle AQReceiving
for modern in 0 1; do
  clang++ -std=c++17 -DAQ_RECEIVING_TEST -DAQ_MODERN_INTEGRATION=$modern -fobjc-arc -fblocks \
    -I Sources/AirQuickTweak -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" \
    -x objective-c++ -c "$dir/AQReceiving.inc" -o "$dir/receiving.o"
  clang++ -std=c++17 -DAQ_RECEIVING_TEST -DAQ_MODERN_INTEGRATION=$modern -fobjc-arc -fblocks -I "$dir" -I Sources/AirQuickTweak -c tests/integration/P2PLifecycleFixture.mm -o "$dir/fixture.o"
  xcrun swiftc -swift-version 5 AirQuickCore/tests/core/OutgoingBridgeMocks.swift AirQuickCore/Sources/AirQuickCore/AQNearbyBridge.swift tests/integration/P2PLifecycleFixture.swift "$dir/receiving.o" "$dir/fixture.o" -Xlinker -lc++ -o "$dir/check"
  "$dir/check"
done
