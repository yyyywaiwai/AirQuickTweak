#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-receiving-class.XXXXXX")
trap 'rm -rf "$dir"' EXIT HUP INT TERM
./tests/tweak/prepare-logos.sh "$dir" AQReceiving
xcrun clang++ -I "$dir" -I Sources/AirQuickTweak \
    -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -O2 -std=c++17 -fobjc-arc -fblocks -Wall -Wextra -Werror -Wno-unused-parameter -framework Foundation \
    tests/tweak/AQReceivingClassLoaderTests.mm -o "$dir/test"
"$dir/test"
