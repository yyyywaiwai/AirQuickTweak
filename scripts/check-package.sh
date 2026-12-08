#!/bin/bash
set -euo pipefail
legacy=0
if [[ ${1:-} == --legacy ]]; then
  legacy=1; shift
  echo "Legacy mode: old package ID is accepted and SDK license completeness is not checked; use only for historical rollback." >&2
fi
[[ $# == 1 && -f $1 ]] || { echo "Usage: $0 [--legacy] package.deb" >&2; exit 2; }
package=$1
package_id=$(dpkg-deb -f "$package" Package)
version=$(dpkg-deb -f "$package" Version)
case "$package_id" in
  com.yyyywaiwai.airquick) ;;
  dev.airquick) [[ $legacy == 1 ]] || { echo 'Old package ID requires --legacy' >&2; exit 1; } ;;
  *) echo "Unexpected package ID: $package_id" >&2; exit 1 ;;
esac
doc="var/jb/usr/share/doc/$package_id"
[[ $(dpkg-deb -f "$package" Architecture) == iphoneos-arm64 ]] || { echo 'Unexpected package architecture' >&2; exit 1; }
contents=$(dpkg-deb -c "$package")
paths=$(awk '{print $NF}' <<< "$contents" | sed "s|^\./||")
required=(
  var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuick.dylib
  var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuick.plist
  var/jb/Library/Frameworks/AirQuickCore.framework/AirQuickCore
  var/jb/Library/Frameworks/AirQuickCore.framework/Info.plist
  "$doc/THIRD_PARTY_NOTICES.md"
  "$doc/NearDrop-UNLICENSE"
  "$doc/SwiftProtobuf-LICENSE"
  "$doc/SwiftECC-LICENSE"
  "$doc/BigInt-LICENSE"
  "$doc/ASN1-LICENSE"
)
if [[ $legacy == 0 ]]; then
  required+=(
    "$doc/LICENSE"
    "$doc/GoogleNearby-LICENSE"
    "$doc/GoogleProtobuf-LICENSE"
    "$doc/UTF8Range-LICENSE"
    "$doc/UKEY2-LICENSE"
    "$doc/UKEY2-NOTICE"
    "$doc/NlohmannJson-LICENSE"
    "$doc/MurmurHash3-source.txt"
    "$doc/Abseil-LICENSE"
    "$doc/BoringSSL-LICENSE"
  )
fi
if [[ $version != 0.1.0 && $version != 0.1.1 ]]; then
  required+=(var/jb/usr/libexec/AirQuickWiFiHelper var/jb/Library/LaunchDaemons/com.yyyywaiwai.airquick.wifi-helper.plist)
fi
if [[ $package_id == com.yyyywaiwai.airquick ]] && dpkg --compare-versions "$version" ge 0.1.15; then
  required+=(var/jb/usr/libexec/AirQuickBLEPermission)
fi
preferences=var/jb/Library/PreferenceLoader/Preferences/AirQuick.plist
icon=$(dpkg-deb -f "$package" Icon)
if [[ -n $icon ]]; then
  [[ $icon == file:///var/jb/Library/PreferenceLoader/Preferences/AirQuick@3x.png ]] || { echo 'Unexpected package icon' >&2; exit 1; }
  required+=(var/jb/Library/PreferenceLoader/Preferences/AirQuick.png
             var/jb/Library/PreferenceLoader/Preferences/AirQuick@2x.png
             var/jb/Library/PreferenceLoader/Preferences/AirQuick@3x.png)
fi
check_preferences=0
check_prefs_bundle=0
if [[ $package_id == com.yyyywaiwai.airquick ]] && dpkg --compare-versions "$version" ge 0.1.6; then
  check_preferences=1
  required+=("$preferences")
  dpkg-deb -f "$package" Depends | grep -Eq '(^|,)[[:space:]]*preferenceloader([[:space:]]*\([^)]*\))?[[:space:]]*(,|$)' || { echo 'Missing preferenceloader dependency' >&2; exit 1; }
  if dpkg --compare-versions "$version" ge 0.1.15; then
    check_prefs_bundle=1
    prefs_bundle=var/jb/Library/PreferenceBundles/AirQuickPrefs.bundle
    required+=(
      "$prefs_bundle/AirQuickPrefs"
      "$prefs_bundle/Info.plist"
      "$prefs_bundle/Root.plist"
      "$prefs_bundle/AirQuick.png"
      "$prefs_bundle/AirQuick@2x.png"
      "$prefs_bundle/AirQuick@3x.png"
      "$prefs_bundle/HeaderIcon.png"
      "$prefs_bundle/HeaderIcon@2x.png"
      "$prefs_bundle/HeaderIcon@3x.png"
      "$prefs_bundle/en.lproj/Root.strings"
      "$prefs_bundle/ja.lproj/Root.strings"
      "$prefs_bundle/zh-Hans.lproj/Root.strings"
    )
  fi
fi
progress_helpers=()
if [[ $package_id == com.yyyywaiwai.airquick ]] && dpkg --compare-versions "$version" ge 0.1.7; then
  progress_helpers=(var/jb/usr/lib/AirQuickModernProgress18.dylib var/jb/usr/lib/AirQuickModernProgress27.dylib)
  required+=("${progress_helpers[@]}")
fi
for file in "${required[@]}"; do
  grep -Fxq "$file" <<< "$paths" || { echo "Missing: $file" >&2; exit 1; }
done
plist=$(mktemp "${TMPDIR:-/tmp}/airquick-plist.XXXXXX")
trap 'rm -f "$plist"' EXIT
plist_path=$(awk '{print $NF}' <<< "$contents" | grep -E '^(\./)?var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuick[.]plist$')
dpkg-deb --fsys-tarfile "$package" | tar -xOf - "$plist_path" > "$plist"
[[ $(plutil -extract Filter json -o - "$plist") == '{"Executables":["sharingd","AirDrop"]}' ]] || { echo "Unexpected tweak filter" >&2; exit 1; }
if [[ $check_preferences == 1 ]]; then
  archive_path=$(awk '{print $NF}' <<< "$contents" | grep -E "^(\./)?$preferences$")
  dpkg-deb --fsys-tarfile "$package" | tar -xOf - "$archive_path" > "$plist"
  if [[ -n $icon ]]; then
    [[ $(plutil -extract entry.icon raw -o - "$plist") == AirQuick.png ]] || { echo 'Unexpected PreferenceLoader icon' >&2; exit 1; }
  fi
  [[ $(plutil -extract entry.cell raw -o - "$plist") == PSLinkCell &&
     $(plutil -extract entry.label raw -o - "$plist") == AirQuick ]] || { echo 'Unexpected PreferenceLoader entry' >&2; exit 1; }
  if [[ $check_prefs_bundle == 1 ]]; then
    [[ $(plutil -extract entry.bundle raw -o - "$plist") == AirQuickPrefs &&
       $(plutil -extract entry.detail raw -o - "$plist") == AQRootListController &&
       $(plutil -extract entry.isController raw -expect bool -o - "$plist") == true ]] || { echo 'Unexpected PreferenceBundle entry' >&2; exit 1; }
    archive_path=$(awk '{print $NF}' <<< "$contents" | grep -E "^(\./)?$prefs_bundle/Info[.]plist$")
    dpkg-deb --fsys-tarfile "$package" | tar -xOf - "$archive_path" > "$plist"
    [[ $(plutil -extract CFBundleExecutable raw -o - "$plist") == AirQuickPrefs &&
       $(plutil -extract NSPrincipalClass raw -o - "$plist") == AQRootListController &&
       $(plutil -extract CFBundleShortVersionString raw -o - "$plist") == "$version" ]] || { echo 'Unexpected PreferenceBundle Info.plist' >&2; exit 1; }
    archive_path=$(awk '{print $NF}' <<< "$contents" | grep -E "^(\./)?$prefs_bundle/Root[.]plist$")
    dpkg-deb --fsys-tarfile "$package" | tar -xOf - "$archive_path" > "$plist"
    item_count=$(plutil -extract items raw -expect array -o - "$plist") && [[ $item_count =~ ^[1-9][0-9]*$ ]] || { echo 'Unexpected third-party licenses link' >&2; exit 1; }
    for ((item = 0; item < item_count; item++)); do
      if [[ $(plutil -extract "items.$item.cell" raw -expect string -o - "$plist" 2>/dev/null) == PSLinkCell &&
            $(plutil -extract "items.$item.detail" raw -expect string -o - "$plist" 2>/dev/null) == AQLicensesListController ]]; then
        break
      fi
    done
    (( item < item_count )) || { echo 'Unexpected third-party licenses link' >&2; exit 1; }
  fi
  if [[ -n $icon ]]; then
    [[ $(plutil -extract items.2.cell raw -o - "$plist") == PSGroupCell &&
       $(plutil -extract items.2.label raw -expect string -o - "$plist") == 'Quick Share device name' &&
       $(plutil -extract items.3.cell raw -o - "$plist") == PSEditTextCell &&
       $(plutil -type items.3.label "$plist") == string &&
       $(plutil -extract items.3.label raw -o - "$plist") == '' &&
       $(plutil -extract items.3.defaults raw -o - "$plist") == com.yyyywaiwai.airquick &&
       $(plutil -extract items.3.key raw -o - "$plist") == QuickShareDeviceName &&
       $(plutil -extract items.3.default raw -o - "$plist") == '' &&
       $(plutil -extract items.3.autoCaps raw -expect string -o - "$plist") == none &&
       $(plutil -extract items.3.textFieldShouldPopOnReturn raw -expect bool -o - "$plist") == true &&
       $(plutil -extract items.3.PostNotification raw -o - "$plist") == com.yyyywaiwai.airquick/preferences-changed ]] || { echo 'Unexpected Quick Share device name setting' >&2; exit 1; }
  fi
  [[ $(plutil -extract title raw -o - "$plist") == AirQuick &&
     $(plutil -extract items.1.cell raw -o - "$plist") == PSSwitchCell &&
     $(plutil -extract items.1.label raw -o - "$plist") == 'Disable 10min restrictions' &&
     $(plutil -extract items.1.default raw -expect bool -o - "$plist") == false &&
     $(plutil -extract items.1.defaults raw -o - "$plist") == com.yyyywaiwai.airquick &&
     $(plutil -extract items.1.key raw -o - "$plist") == DisableEveryoneTimeout &&
     $(plutil -extract items.1.PostNotification raw -o - "$plist") == com.yyyywaiwai.airquick/preferences-changed ]] || { echo 'Unexpected PreferenceLoader settings' >&2; exit 1; }
fi
dual_arch_binaries=(
  var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuick.dylib
  var/jb/Library/Frameworks/AirQuickCore.framework/AirQuickCore
  ${progress_helpers[@]+"${progress_helpers[@]}"}
)
if [[ $check_prefs_bundle == 1 ]]; then
  dual_arch_binaries+=("$prefs_bundle/AirQuickPrefs")
fi
for file in "${dual_arch_binaries[@]}"; do
  archive_path=$(awk '{print $NF}' <<< "$contents" | grep -E "^(\./)?$file$")
  dpkg-deb --fsys-tarfile "$package" | tar -xOf - "$archive_path" > "$plist"
  archs=(arm64e)
  [[ $legacy == 1 ]] || archs+=(arm64)
  for arch in "${archs[@]}"; do
    xcrun lipo -verify_arch "$arch" "$plist" || { echo "Missing $arch: $file" >&2; exit 1; }
  done
done
if [[ $package_id == com.yyyywaiwai.airquick ]] && dpkg --compare-versions "$version" ge 0.1.15; then
  file=var/jb/usr/libexec/AirQuickBLEPermission
  archive_path=$(awk '{print $NF}' <<< "$contents" | grep -E "^(\./)?$file$")
  dpkg-deb --fsys-tarfile "$package" | tar -xOf - "$archive_path" > "$plist"
  xcrun lipo -verify_arch arm64 "$plist" || { echo "Missing arm64: $file" >&2; exit 1; }
fi
printf '%s\n' "$contents"
