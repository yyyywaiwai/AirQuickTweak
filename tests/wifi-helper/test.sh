#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
out=$(mktemp -d "${TMPDIR:-/tmp}/aq-wifi-protocol.XXXXXX")
trap 'rm -rf "$out"' EXIT HUP INT TERM
xcrun clang++ -std=c++17 -fobjc-arc -Wall -Wextra tests/wifi-helper/ProtocolTests.mm -framework Foundation -o "$out/check"
"$out/check"
xcrun clang++ -std=c++17 -fobjc-arc -Wall -Wextra tests/wifi-helper/HotspotConnectionTests.mm -framework Foundation -o "$out/hotspot"
"$out/hotspot"
xcrun clang -std=gnu11 -fobjc-arc -Wno-c2x-extensions -Wno-unused-parameter -Wno-nullability-completeness tests/wifi-helper/JoinerTests.m -framework Foundation -o "$out/joiner"
"$out/joiner"
xcrun clang -std=gnu11 -fobjc-arc -Wall -Wextra tests/wifi-helper/ListenerTests.m -framework Foundation -o "$out/listener"
"$out/listener"
