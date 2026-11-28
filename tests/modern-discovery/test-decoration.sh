#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-decoration-test.XXXXXX")
trap 'rm -rf "$dir"' EXIT
xcrun swiftc -module-name DeviceDiscoveryUI -enable-library-evolution -emit-library tests/modern-discovery/decoration_swift_fixture.swift -o "$dir/libDeviceDiscoveryUI.dylib"
xcrun clang++ -std=c++17 -DAQ_DECORATION_FIXTURE_MOCK=1 -fobjc-arc -fblocks -framework Foundation tests/modern-discovery/decoration_adapter_tests.mm -o "$dir/test"
"$dir/test" "$dir/libDeviceDiscoveryUI.dylib"
xcrun clang++ -std=c++17 -DAQ_DECORATION_FIXTURE_MOCK=1 -fobjc-arc -fblocks -framework Foundation tests/modern-discovery/decoration_device_fixture.mm -o "$dir/fixture"
"$dir/fixture" "$dir/libDeviceDiscoveryUI.dylib"
./tests/modern-discovery/build-device-decoration-fixture.sh "$dir/fixture-ios17"
echo "PASS decoration adapter and device fixture compile"
