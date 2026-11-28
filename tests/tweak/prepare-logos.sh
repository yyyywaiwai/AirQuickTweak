#!/bin/sh
set -eu
out=$1
shift
mkdir -p "$out"
for name in "$@"; do
    source="Sources/AirQuickTweak/$name.x"
    [ -f "$source" ] || source="Sources/AirQuickTweak/$name.xm"
    "${THEOS:-$HOME/theos}/bin/logos.pl" "$source" > "$out/$name.inc"
done
