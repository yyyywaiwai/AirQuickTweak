#!/bin/bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
product="Build/Products/Release-iphoneos"
mkdir -p "$product/AirQuickCore.framework" AirQuickCore/Sources/AirQuickCore scripts AirQuickCore/scripts AirQuickCore/vendor/google-nearby/patches
cp "$repo/Makefile" .
cp "$repo/scripts/core-build-key.sh" scripts/
touch AirQuickCore/project.yml scripts/build-package.sh AirQuickCore/scripts/{build-framework,resolve-packages,prepare-nearby-sdk}.sh AirQuickCore/Sources/AirQuickCore/Core.swift \
  AirQuickCore/vendor/google-nearby/{Package.resolved,source-files.sha256,source-symlinks.tsv,patches/test.patch}
echo 'Version: 0.1.13' > control
echo core > "$product/AirQuickCore.framework/AirQuickCore"
receipt() { (cd "$product" && shasum -a 256 AirQuickCore.framework/AirQuickCore); }
verify() { "${AQ_MAKE:-$(command -v gmake || command -v make)}" verify-core-framework AQ_CORE_DERIVED_DATA="$tmp"; }
reject() { if verify > /dev/null 2>&1; then echo "Accepted $1" >&2; exit 1; fi; }

receipt > airquick-framework.sha256
reject 'legacy binary-only receipt'
receipt > "airquick-framework-$(./scripts/core-build-key.sh).sha256"
verify
echo 'Version: 0.1.14' > control
reject 'old binary and its matching receipt under a new version'
echo 'Version: 0.1.13' > control
touch AirQuickCore/Sources/AirQuickCore/Added.swift
reject 'added Core source at the same version'
mv AirQuickCore/Sources/AirQuickCore/Added.swift .
echo change >> AirQuickCore/vendor/google-nearby/patches/test.patch
reject 'changed SDK patch'
: > AirQuickCore/vendor/google-nearby/patches/test.patch
verify
echo other > "$product/AirQuickCore.framework/AirQuickCore"
reject 'substituted binary'
echo 'PASS Core build receipt: only matching inputs and binary can be packaged'
