#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIR=${TMPDIR:-/tmp}/airquick-modern-progress18-$$
trap 'rm -rf "$DIR"' EXIT
mkdir -p "$DIR/mock" "$DIR/stubs"
xcrun swiftc -emit-library -emit-module -enable-library-evolution -module-name Sharing "$ROOT/tests/modern-progress18/SharingMock.swift" -emit-module-path "$DIR/mock/Sharing.swiftmodule" -o "$DIR/mock/libSharing.dylib" -Xlinker -install_name -Xlinker @rpath/libSharing.dylib
xcrun swiftc -emit-library -emit-module -enable-library-evolution -module-name DeviceDiscoveryUI -I "$DIR/mock" -L "$DIR/mock" -lSharing "$ROOT/tests/modern-progress18/DeviceDiscoveryUIMock.swift" -emit-module-path "$DIR/mock/DeviceDiscoveryUI.swiftmodule" -o "$DIR/mock/libDeviceDiscoveryUI.dylib" -Xlinker -install_name -Xlinker @rpath/libDeviceDiscoveryUI.dylib
xcrun swiftc -emit-module -parse-as-library -enable-library-evolution -module-name Sharing "$ROOT/Sources/AirQuickModernProgress/Stubs/Sharing.swift" -emit-module-path "$DIR/stubs/Sharing.swiftmodule"
xcrun swiftc -emit-module -parse-as-library -enable-library-evolution -module-name DeviceDiscoveryUI -I "$DIR/stubs" "$ROOT/Sources/AirQuickModernProgress/Stubs/DeviceDiscoveryUI.swift" -emit-module-path "$DIR/stubs/DeviceDiscoveryUI.swiftmodule"
xcrun swiftc -D AQ_PROGRESS_TEST -parse-as-library -I "$DIR/stubs" -c "$ROOT/Sources/AirQuickModernProgress/ModernProgress.swift" -o "$DIR/adapter.o"
xcrun swiftc -import-objc-header "$ROOT/tests/modern-progress18/Adapter.h" -I "$DIR/mock" -L "$DIR/mock" -lSharing -lDeviceDiscoveryUI "$DIR/adapter.o" "$ROOT/tests/modern-progress18/main.swift" -o "$DIR/test" -Xlinker -rpath -Xlinker "$DIR/mock"
"$DIR/test"
