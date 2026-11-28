#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-modern-native.XXXXXX")
trap 'rm -rf "$dir"' EXIT HUP INT TERM
./tests/tweak/prepare-logos.sh "$dir" AQModernDiscovery
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang++ -I "$dir" -I Sources/AirQuickTweak \
    -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -O2 -std=c++17 -isysroot "$sdk" -fobjc-arc -fblocks -Wall -Wextra -Werror \
  -framework Foundation tests/modern-discovery/native_mock_test.mm -o "$dir/native-mock"
"$dir/native-mock"
ios_sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos clang -I Sources/AirQuickTweak -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -x objective-c -arch arm64e -isysroot "$ios_sdk" -miphoneos-version-min=17.0 \
  -fobjc-arc -fblocks -Wall -Wextra -Werror -fsyntax-only "$dir/AQModernDiscovery.inc"
printf '%s\n' 'PASS iOS arm64e modern bridge compile-only'
