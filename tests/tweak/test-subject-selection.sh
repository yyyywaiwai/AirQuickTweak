#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build/tests
./tests/tweak/prepare-logos.sh .build/tests AQSubjectSelection
clang++ -I .build/tests -I Sources/AirQuickTweak -std=c++17 -fobjc-arc -fblocks -I "${THEOS:-$HOME/theos}/vendor/include" -F "${THEOS:-$HOME/theos}/vendor/lib" -c tests/tweak/SubjectSelectionABI.mm -o .build/tests/subject-selection.o
# Swift top-level fixture must be named main.swift.
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
cp tests/tweak/SubjectSelectionABI.swift "$d/main.swift"
swiftc AirQuickCore/Sources/AirQuickCore/AQUUIDSubject.swift "$d/main.swift" .build/tests/subject-selection.o -framework Foundation -framework Combine -Xlinker -lc++ -o .build/tests/subject-selection
.build/tests/subject-selection
