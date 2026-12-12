#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
THEOS=${THEOS:-$HOME/theos}
[[ -d AirQuickCore/Sources/AirQuickCore ]] || { echo 'AirQuickCore submodule is missing; run: git submodule update --init --recursive' >&2; exit 1; }
if grep -nER 'MSHook(MessageEx|Function)[[:space:]]*\(|method_(setImplementation|exchangeImplementations)[[:space:]]*\(|objc_msgSend|__attribute__.*constructor' Sources/AirQuickTweak diagnostics --include='*.m' --include='*.mm' --include='*.x' --include='*.xm'; then
  echo 'Use Logos hooks and Objective-C messaging in tweak sources' >&2
  exit 1
fi
./tests/tweak/prepare-logos.sh .build/tests AQLifecycle AQReceiving AQModernIntegration
python3 ./tests/packaging/test-package-id.py
./tests/packaging/test-core-build-key.sh
python3 ./tests/packaging/test-install.py
python3 ./tests/packaging/test-postinst.py
python3 ./tests/packaging/test-ble-permission.py
python3 ./tests/packaging/test-preferences.py
./tests/prefs/test-license-files.sh
python3 ./tests/packaging/test-icons.py
./tests/tweak/test-everyone-timeout.sh
./tests/diagnostics/test.sh
./tests/tweak/test-stock-fallbacks.sh
./tests/tweak/test-endpoint-metadata.sh
./tests/tweak/test-subject-selection.sh
clang++ -std=c++17 -fobjc-arc -fblocks -framework Foundation tests/tweak/AQBlockTests.mm -o .build/tests/block
.build/tests/block
for modern in 0 1; do
  clang++ -std=c++17 -DAQ_MODERN_INTEGRATION=$modern -fobjc-arc -fblocks -I .build/tests -I Sources/AirQuickTweak -framework Foundation tests/AQLifecycle/main.mm -o .build/tests/lifecycle-$modern
  .build/tests/lifecycle-$modern
done
clang++ -std=c++17 -DAQ_RECEIVING_TEST -fobjc-arc -fblocks -framework Foundation \
  -I Sources/AirQuickTweak -I "$THEOS/vendor/include" -F "$THEOS/vendor/lib" \
  -x objective-c++ .build/tests/AQReceiving.inc tests/AQReceiving/main.mm -o .build/tests/receiving
.build/tests/receiving
./tests/tweak/test-receiving-class-loader.sh
./tests/tweak/test-receiving-legacy.sh
./tests/integration/test-p2p-lifecycle-integrated.sh
./tests/wifi-helper/test.sh
./tests/modern-discovery/test-native-mock.sh
./tests/modern-discovery/test-decoration.sh
./tests/modern-progress18/test.sh
./tests/tweak/test-browser-progress.sh
./tests/tweak/test-modern-item-cache.sh
clang++ -std=c++17 -fobjc-arc -fblocks -I "$THEOS/vendor/include" -F "$THEOS/vendor/lib" \
  -I .build/tests -I Sources/AirQuickTweak -framework Foundation tests/tweak/AQModernIntegrationTests.mm -o .build/tests/modern-integration
.build/tests/modern-integration
clang++ -std=c++17 -fobjc-arc -fblocks -framework Foundation \
  -c tests/tweak/AQModernProviderFilesTests.mm -o .build/tests/modern-provider.o
xcrun swiftc AirQuickCore/Sources/AirQuickCore/AQFolderTransfer.swift .build/tests/modern-provider.o \
  -parse-as-library -Xlinker -lc++ -o .build/tests/modern-provider
.build/tests/modern-provider
