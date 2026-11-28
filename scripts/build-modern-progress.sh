#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${AQ_MODERN_PROGRESS_BUILD_DIR:-"$ROOT/.build/modern-progress"}
SRC="$ROOT/Sources/AirQuickModernProgress"
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
rm -f "$OUT/source.sha256" "$OUT/helpers.sha256"
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
for VERSION in 18 27; do
  for ARCH in arm64 arm64e; do
    DIR="$OUT/ios$VERSION/$ARCH"
    mkdir -p "$DIR/Sharing.framework" "$DIR/DeviceDiscoveryUI.framework"
    FLAGS=(-target "$ARCH-apple-ios15.0" -sdk "$SDK" -enable-library-evolution -parse-as-library -I "$DIR")
    xcrun swiftc "${FLAGS[@]}" -module-name Sharing -emit-module "$SRC/Stubs/Sharing.swift" -emit-module-path "$DIR/Sharing.swiftmodule"
    xcrun swiftc "${FLAGS[@]}" -module-name DeviceDiscoveryUI -emit-module "$SRC/Stubs/DeviceDiscoveryUI.swift" -emit-module-path "$DIR/DeviceDiscoveryUI.swiftmodule"
    xcrun swiftc "${FLAGS[@]}" -module-name AirQuickModernProgress -emit-object "$SRC/ModernProgress.swift" -o "$DIR/ModernProgress.o"
    xcrun nm -u "$DIR/ModernProgress.o" > "$DIR/undefined.txt"
    python3 - "$DIR" "$ARCH" "$VERSION" <<'PY'
import pathlib, sys
root, arch, version = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
syms = [line.strip() for line in (root / 'undefined.txt').read_text().splitlines()]
ddroot = 'PrivateFrameworks' if version == '18' else 'Frameworks'
for name, prefix, install in [
    ('Sharing', '_$s7Sharing', '/System/Library/PrivateFrameworks/Sharing.framework/Sharing'),
    ('DeviceDiscoveryUI', '_$s17DeviceDiscoveryUI', f'/System/Library/{ddroot}/DeviceDiscoveryUI.framework/DeviceDiscoveryUI')]:
    selected = sorted({s for s in syms if s.startswith(prefix)})
    if not selected: raise SystemExit(f'missing {name} references')
    tbd = f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ {arch}-ios ]\ninstall-name: '{install}'\nexports:\n  - targets: [ {arch}-ios ]\n    symbols: [ " + ', '.join("'" + s + "'" for s in selected) + " ]\n...\n"
    (root / (name + '.framework') / (name + '.tbd')).write_text(tbd)
PY
    xcrun swiftc -target "$ARCH-apple-ios15.0" -sdk "$SDK" -emit-library "$DIR/ModernProgress.o" \
      -F "$DIR" -framework Sharing -framework DeviceDiscoveryUI -framework SwiftUI -framework Foundation \
      -Xlinker -install_name -Xlinker "/usr/lib/AirQuickModernProgress$VERSION.dylib" \
      -o "$DIR/AirQuickModernProgress.dylib"
  done
  xcrun lipo -create "$OUT/ios$VERSION/arm64/AirQuickModernProgress.dylib" "$OUT/ios$VERSION/arm64e/AirQuickModernProgress.dylib" -output "$OUT/ios$VERSION/AirQuickModernProgress.dylib"
  echo "$OUT/ios$VERSION/AirQuickModernProgress.dylib"
done

(cd "$ROOT" && shasum -a 256 Sources/AirQuickModernProgress/ModernProgress.swift Sources/AirQuickModernProgress/Stubs/Sharing.swift Sources/AirQuickModernProgress/Stubs/DeviceDiscoveryUI.swift scripts/build-modern-progress.sh) > "$OUT/source.sha256"
(cd "$OUT" && shasum -a 256 ios18/AirQuickModernProgress.dylib ios27/AirQuickModernProgress.dylib) > "$OUT/helpers.sha256"
