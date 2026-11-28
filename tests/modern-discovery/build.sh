#!/bin/sh
# Build and sign locally; never installs, executes, or changes device trust.
set -eu
cd "$(dirname "$0")/../.."
mkdir -p .build/modern-discovery
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos clang -arch arm64e -isysroot "$sdk" -miphoneos-version-min=17.0 \
  -fobjc-arc -fblocks -Wall -Wextra -Werror -c tests/modern-discovery/fixture.m -o .build/modern-discovery/fixture.o
xcrun --sdk iphoneos swiftc -target arm64e-apple-ios17.0 -sdk "$sdk" \
  -import-objc-header tests/modern-discovery/fixture.h tests/modern-discovery/main.swift \
  .build/modern-discovery/fixture.o -framework Foundation -framework Network \
  -o .build/modern-discovery/aq-browser-fixture
ldid -S .build/modern-discovery/aq-browser-fixture
