#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
compgen -G 'Sources/AirQuickTweak/*.x' >/dev/null || { echo 'Tweak source is missing' >&2; exit 1; }
[[ -d AirQuickCore/Sources/AirQuickCore ]] || { echo 'AirQuickCore submodule is missing; run: git submodule update --init --recursive' >&2; exit 1; }
export THEOS="${THEOS:-$HOME/theos}"
export AQ_CORE_DERIVED_DATA="${AQ_CORE_DERIVED_DATA:-$PWD/.build/core-p2p}"
export AQ_SOURCE_PACKAGES_DIR="${AQ_SOURCE_PACKAGES_DIR:-$AQ_CORE_DERIVED_DATA/SourcePackages}"
export AQ_MODERN_PROGRESS_BUILD_DIR="${AQ_MODERN_PROGRESS_BUILD_DIR:-$PWD/.build/modern-progress}"
THEOS_DATA_DIR="${AQ_THEOS_DATA_DIR:-$PWD/.theos}"
MAKE_TOOL="${AQ_MAKE:-$(command -v gmake || printf '%s' make)}"
mkdir -p "$AQ_CORE_DERIVED_DATA" "$AQ_SOURCE_PACKAGES_DIR" "$THEOS_DATA_DIR"
export AQ_CORE_DERIVED_DATA="$(cd "$AQ_CORE_DERIVED_DATA" && pwd -P)"
export AQ_SOURCE_PACKAGES_DIR="$(cd "$AQ_SOURCE_PACKAGES_DIR" && pwd -P)"
THEOS_DATA_DIR="$(cd "$THEOS_DATA_DIR" && pwd -P)"
if [[ -n "${AQ_PACKAGE_DIR:-}" ]]; then
  mkdir -p "$AQ_PACKAGE_DIR"
  AQ_PACKAGE_DIR="$(cd "$AQ_PACKAGE_DIR" && pwd -P)"
fi
core_key=$(./scripts/core-build-key.sh)
receipt="$AQ_CORE_DERIVED_DATA/airquick-framework-$core_key.sha256"
rm -f "$receipt"
./AirQuickCore/scripts/build-framework.sh
[[ "$(./scripts/core-build-key.sh)" == "$core_key" ]] || { echo 'Core inputs changed during build' >&2; exit 1; }
(cd "$AQ_CORE_DERIVED_DATA/Build/Products/Release-iphoneos" && \
  shasum -a 256 AirQuickCore.framework/AirQuickCore > "$receipt")
./scripts/build-modern-progress.sh
# shortcut: omit dSYM while dsymutil hangs on this host; restore it when fixed.
make_args=(package FINALPACKAGE=1 TARGET_DSYMUTIL= "_THEOS_LOCAL_DATA_DIR=$THEOS_DATA_DIR")
[[ -z "${AQ_PACKAGE_DIR:-}" ]] || make_args+=("THEOS_PACKAGE_DIR=$AQ_PACKAGE_DIR")
"$MAKE_TOOL" "${make_args[@]}"
package=$(cat "$THEOS_DATA_DIR/last_package")
./scripts/check-package.sh "$package"
printf '\nPackage: %s\n' "$package"
