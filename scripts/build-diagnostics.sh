#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
export THEOS="${THEOS:-$HOME/theos}"
mkdir -p .build/diagnostics packages
make_tool=${AQ_MAKE:-$(command -v gmake || printf '%s' make)}
"$make_tool" -C diagnostics clean package FINALPACKAGE=1 TARGET_DSYMUTIL= \
  "_THEOS_LOCAL_DATA_DIR=$root/.build/diagnostics/theos" "THEOS_PACKAGE_DIR=$root/packages"
package=$(cat .build/diagnostics/theos/last_package)
[[ $(dpkg-deb -f "$package" Package) == com.yyyywaiwai.airquick.diagnostics ]]
[[ $(dpkg-deb -f "$package" Architecture) == iphoneos-arm64 ]]
[[ $(dpkg-deb -f "$package" Depends) == 'firmware (>= 15.0), mobilesubstrate, uikittools' ]]
temp=$(mktemp -d); trap 'rm -rf "$temp"' EXIT
dpkg-deb -x "$package" "$temp"
dylib="$temp/var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuickDiagnostics.dylib"
for binary in "$dylib" "$temp/var/jb/usr/libexec/airquick-diagnostics-logger" "$temp/var/jb/Applications/AirQuickDiagnosticsApp.app/AirQuickDiagnosticsApp"; do
  for arch in arm64 arm64e; do
    xcrun lipo -verify_arch "$arch" "$binary"
    xcrun vtool -arch "$arch" -show-build "$binary" | grep -Eq 'minos[[:space:]]+15\.0'
  done
done
[[ $(plutil -extract Filter json -o - "$temp/var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuickDiagnostics.plist") == '{"Executables":["sharingd","AirDrop"]}' ]]
if xcrun otool -L "$dylib" | grep -Eq 'AirQuickCore|UIKit'; then
  echo 'Diagnostic tweak unexpectedly links product/UI frameworks' >&2; exit 1
fi
[[ $(plutil -extract Label raw -o - "$temp/var/jb/Library/LaunchDaemons/com.yyyywaiwai.airquick.diagnostics.logger.plist") == com.yyyywaiwai.airquick.diagnostics.logger ]]
[[ $(plutil -extract CFBundleIdentifier raw -o - "$temp/var/jb/Applications/AirQuickDiagnosticsApp.app/Info.plist") == com.yyyywaiwai.airquick.diagnostics.app ]]
[[ $(plutil -extract MinimumOSVersion raw -o - "$temp/var/jb/Applications/AirQuickDiagnosticsApp.app/Info.plist") == 15.0 ]]
for arch in arm64 arm64e; do
  xcrun lipo "$temp/var/jb/usr/libexec/airquick-diagnostics-logger" -thin "$arch" -output "$temp/logger-$arch"
  ldid -e "$temp/logger-$arch" > "$temp/entitlements.plist"
python3 - "$temp/entitlements.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as source:
    entitlements = plistlib.load(source)
assert entitlements['com.apple.private.logging.stream'] is True
assert entitlements['com.apple.private.logging.diagnostic'] is True
assert 'com.apple.private.set-atm-diagnostic-flag' not in entitlements
PY
done
shasum -a 256 "$package"
python3 - "$package" "$root" "$(dpkg-deb -f "$package" Version)" <<'PY'
import sys
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
package, root = Path(sys.argv[1]), Path(sys.argv[2])
bundle = package.with_name(f'AirQuickDiagnostics-{sys.argv[3]}-rootless.zip')
with ZipFile(bundle, 'w', ZIP_DEFLATED) as archive:
    archive.write(package, package.name)
    archive.write(root / 'scripts/collect-ios-diagnostics.py', 'collect-ios-diagnostics.py')
    archive.write(root / 'diagnostics/README.md', 'README.md')
print(bundle)
PY
