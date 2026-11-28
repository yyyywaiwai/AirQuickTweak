#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-everyone-timeout.XXXXXX")
trap 'rm -rf "$dir"' EXIT HUP INT TERM
./tests/tweak/prepare-logos.sh "$dir" AQEveryoneTimeout
xcrun clang++ -I "$dir" -I Sources/AirQuickTweak \
    -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -std=c++17 -fobjc-arc -fblocks -Wall -Wextra -Werror -Wno-unused-parameter \
    -framework Foundation tests/tweak/AQEveryoneTimeoutTests.mm -o "$dir/test"
"$dir/test"
