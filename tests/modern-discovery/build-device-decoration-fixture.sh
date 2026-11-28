#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
if [ "$#" -gt 1 ]; then echo "usage: $0 [output]" >&2; exit 2; fi
if [ "$#" -eq 1 ]; then output=$1; else dir=$(mktemp -d "${TMPDIR:-/tmp}/airquick-dd-fixture.XXXXXX"); output=$dir/decoration-fixture; fi
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun clang++ -target arm64e-apple-ios17.0 -std=c++17 -isysroot "$sdk" -fobjc-arc -Wall -Wextra -Werror \
  -framework Foundation tests/modern-discovery/decoration_device_fixture.mm -o "$output"
echo "Built unsigned arm64e standalone fixture: $output"
