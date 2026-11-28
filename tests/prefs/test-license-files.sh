#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
mkdir -p .build/tests
root=$(mktemp -d "${TMPDIR:-/tmp}/airquick-license-files.XXXXXX")
# The fixture contains a directory without permissions; restore them so the cleanup can remove it.
trap 'chmod -R u+rwx "$root" 2>/dev/null; rm -rf "$root"' EXIT HUP INT TERM
xcrun clang -fobjc-arc -Wall -Wextra -Werror -I Sources/AirQuickPrefs -framework Foundation \
    tests/prefs/LicenseFilesTests.m Sources/AirQuickPrefs/AQLicenseFiles.m -o .build/tests/license-files
.build/tests/license-files "$root"
