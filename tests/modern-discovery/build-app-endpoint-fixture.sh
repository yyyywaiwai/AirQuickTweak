#!/bin/sh
# Build only: deliberately neither signs nor runs the fixture.
set -eu
cd "$(dirname "$0")/../.."
out=.build/modern-discovery-appfixture
mkdir -p "$out"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos clang -arch arm64e -isysroot "$sdk" -miphoneos-version-min=17.0 \
  -fobjc-arc -fblocks -Wall -Wextra -Werror -c tests/modern-discovery/app_endpoint_fixture.m -o "$out/fixture.o"
xcrun --sdk iphoneos swiftc -target arm64e-apple-ios17.0 -sdk "$sdk" \
  -import-objc-header tests/modern-discovery/app_endpoint_fixture.h tests/modern-discovery/app_endpoint_main.swift \
  "$out/fixture.o" -framework Foundation -framework Network -o "$out/aq-app-endpoint-fixture"
printf '%s\n' 'PASS iOS arm64e application-endpoint fixture compile/link only; not signed or run'
