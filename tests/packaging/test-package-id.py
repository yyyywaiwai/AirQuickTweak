#!/usr/bin/env python3
"""Check package identity and documents; xcrun is stubbed, so binaries are not validated."""
import os
import plistlib
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
NEW, OLD = 'com.yyyywaiwai.airquick', 'dev.airquick'
BASE_LICENSES = ['THIRD_PARTY_NOTICES.md', 'NearDrop-UNLICENSE', 'SwiftProtobuf-LICENSE',
                 'SwiftECC-LICENSE', 'BigInt-LICENSE', 'ASN1-LICENSE']
SDK_LICENSES = ['LICENSE', 'GoogleNearby-LICENSE', 'GoogleProtobuf-LICENSE', 'UTF8Range-LICENSE',
                'UKEY2-LICENSE', 'UKEY2-NOTICE', 'NlohmannJson-LICENSE',
                'MurmurHash3-source.txt', 'Abseil-LICENSE', 'BoringSSL-LICENSE']


def run(*args, **kwargs):
    return subprocess.run(args, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kwargs)


def fixture(tmp, name, package, doc_id, sdk=True, architecture='iphoneos-arm64', relations='',
            version='1.0', preferences=True, preferences_key='DisableEveryoneTimeout', preferences_dependency=True, progress=True,
            icons=False, missing_icon=False, ble_helper=True, preferences_icon='AirQuick.png', preferences_name_key='QuickShareDeviceName',
            preferences_auto_caps='none', preferences_name_label='', preferences_pop_on_return=True,
            prefs_bundle=True, prefs_bundle_version=None, prefs_localizations=('en', 'ja', 'zh-Hans'),
            prefs_license_link='last'):
    root = tmp / name
    control = root / 'DEBIAN/control'
    control.parent.mkdir(parents=True)
    depends = 'Depends: preferenceloader\n' if preferences_dependency and package == NEW else ''
    icon = 'Icon: file:///var/jb/Library/PreferenceLoader/Preferences/AirQuick@3x.png\n' if icons else ''
    control.write_text(f'Package: {package}\nVersion: {version}\nArchitecture: {architecture}\n'
                       f'Maintainer: test <test@example.invalid>\nDescription: test\n{depends}{icon}{relations}')
    tweak = root / 'var/jb/Library/MobileSubstrate/DynamicLibraries'
    framework = root / 'var/jb/Library/Frameworks/AirQuickCore.framework'
    docs = root / 'var/jb/usr/share/doc' / doc_id
    for directory in (tweak, framework, docs):
        directory.mkdir(parents=True)
    (tweak / 'AirQuick.plist').write_bytes(plistlib.dumps({'Filter': {'Executables': ['sharingd', 'AirDrop']}}))
    (tweak / 'AirQuick.dylib').write_text(name)
    (framework / 'AirQuickCore').write_text(name)
    (framework / 'Info.plist').write_text(name)
    helper = root / 'var/jb/usr/libexec/AirQuickWiFiHelper'
    helper.parent.mkdir(parents=True)
    helper.write_text(name)
    if ble_helper:
        (helper.parent / 'AirQuickBLEPermission').write_text(name)
    if progress:
        for version_number in (18, 27):
            progress_helper = root / f'var/jb/usr/lib/AirQuickModernProgress{version_number}.dylib'
            progress_helper.parent.mkdir(parents=True, exist_ok=True)
            progress_helper.write_text(name)
    daemon = root / 'var/jb/Library/LaunchDaemons/com.yyyywaiwai.airquick.wifi-helper.plist'
    daemon.parent.mkdir(parents=True)
    daemon.write_bytes((ROOT / 'layout/Library/LaunchDaemons/com.yyyywaiwai.airquick.wifi-helper.plist').read_bytes())
    if preferences:
        settings = root / 'var/jb/Library/PreferenceLoader/Preferences/AirQuick.plist'
        settings.parent.mkdir(parents=True)
        entry_values = plistlib.loads((ROOT / 'layout/Library/PreferenceLoader/Preferences/AirQuick.plist').read_bytes())
        root_values = plistlib.loads((ROOT / 'Sources/AirQuickPrefs/Resources/Root.plist').read_bytes())
        root_values['items'][1]['key'] = preferences_key
        if icons:
            entry_values['entry']['icon'] = preferences_icon
            root_values['items'][3]['key'] = preferences_name_key
            root_values['items'][3]['autoCaps'] = preferences_auto_caps
            root_values['items'][3]['label'] = preferences_name_label
            root_values['items'][3]['textFieldShouldPopOnReturn'] = preferences_pop_on_return
        if prefs_bundle:
            settings.write_bytes(plistlib.dumps(entry_values))
            bundle = root / 'var/jb/Library/PreferenceBundles/AirQuickPrefs.bundle'
            bundle.mkdir(parents=True)
            (bundle / 'AirQuickPrefs').write_text(name)
            info_values = plistlib.loads((ROOT / 'Sources/AirQuickPrefs/Resources/Info.plist').read_bytes())
            info_values['CFBundleShortVersionString'] = version if prefs_bundle_version is None else prefs_bundle_version
            (bundle / 'Info.plist').write_bytes(plistlib.dumps(info_values))
            items = root_values['items']
            link_index = next(i for i, item in enumerate(items) if item.get('detail') == 'AQLicensesListController')
            link = items.pop(link_index)
            if prefs_license_link == 'last':
                items.append(link)
            elif prefs_license_link == 'nonfinal':
                items.extend([link, {'cell': 'PSGroupCell'}])
            (bundle / 'Root.plist').write_bytes(plistlib.dumps(root_values))
            for filename in ('AirQuick.png', 'AirQuick@2x.png', 'AirQuick@3x.png',
                             'HeaderIcon.png', 'HeaderIcon@2x.png', 'HeaderIcon@3x.png',
                             *(f'{language}.lproj/Root.strings' for language in prefs_localizations)):
                (bundle / filename).parent.mkdir(exist_ok=True)
                (bundle / filename).write_bytes((ROOT / 'Sources/AirQuickPrefs/Resources' / filename).read_bytes())
        else:
            legacy_values = {
                'title': root_values['title'],
                'entry': {'cell': 'PSLinkCell', 'label': 'AirQuick', 'icon': entry_values['entry']['icon']},
                'items': root_values['items'],
            }
            settings.write_bytes(plistlib.dumps(legacy_values))
    if icons:
        for filename in ('AirQuick.png', 'AirQuick@2x.png', 'AirQuick@3x.png'):
            if missing_icon and filename == 'AirQuick@3x.png':
                continue
            destination = root / 'var/jb/Library/PreferenceLoader/Preferences' / filename
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes((ROOT / 'layout/Library/PreferenceLoader/Preferences' / filename).read_bytes())
    for license_name in BASE_LICENSES + (SDK_LICENSES if sdk else []):
        (docs / license_name).write_text(name)
    deb = tmp / f'{name}.deb'
    result = run('dpkg-deb', '--build', str(root), str(deb))
    assert result.returncode == 0, result.stderr
    return deb


def main():
    with tempfile.TemporaryDirectory(prefix='airquick-package-test-') as directory:
        tmp = Path(directory)
        bin_dir = tmp / 'bin'
        bin_dir.mkdir()
        xcrun = bin_dir / 'xcrun'
        xcrun.write_text('#!/bin/sh\n[ "$1" = lipo ] && [ "$2" = -verify_arch ] && [ "$3" != "${AQ_FIXTURE_REJECT_ARCH:-}" ] && { [ "$3" = arm64e ] || [ "$3" = arm64 ]; } && [ -f "$4" ]\n')
        xcrun.chmod(0o755)
        env = {**os.environ, 'PATH': f'{bin_dir}{os.pathsep}{os.environ["PATH"]}'}
        new = fixture(tmp, 'new', NEW, NEW, icons=True)
        missing_ble_helper = fixture(tmp, 'missing-ble-helper', NEW, NEW, icons=True, ble_helper=False)
        missing_icon = fixture(tmp, 'missing-icon', NEW, NEW, icons=True, missing_icon=True)
        wrong_preferences_icon = fixture(tmp, 'wrong-preferences-icon', NEW, NEW, icons=True,
                                         preferences_icon='Wrong.png')
        wrong_preferences_name_key = fixture(tmp, 'wrong-preferences-name-key', NEW, NEW, icons=True,
                                             preferences_name_key='WrongKey')
        numeric_preferences_auto_caps = fixture(tmp, 'numeric-preferences-auto-caps', NEW, NEW, icons=True,
                                               preferences_auto_caps=0)
        inline_preferences_name_label = fixture(tmp, 'inline-preferences-name-label', NEW, NEW, icons=True,
                                               preferences_name_label='Quick Share device name')
        disabled_preferences_pop_on_return = fixture(tmp, 'disabled-preferences-pop-on-return', NEW, NEW, icons=True,
                                                    preferences_pop_on_return=False)
        old = fixture(tmp, 'old', OLD, OLD, sdk=False)
        mismatched = fixture(tmp, 'mismatched', NEW, OLD)
        old_mismatched = fixture(tmp, 'old-mismatched', OLD, NEW)
        missing = fixture(tmp, 'missing-sdk', NEW, NEW, sdk=False)
        missing_progress = fixture(tmp, 'missing-progress', NEW, NEW, progress=False)
        wrong_arch = fixture(tmp, 'wrong-arch', NEW, NEW, architecture='all')
        unknown = fixture(tmp, 'unknown', 'invalid.airquick', 'invalid.airquick')
        missing_preferences = fixture(tmp, 'missing-preferences', NEW, NEW, preferences=False)
        missing_prefs_bundle = fixture(tmp, 'missing-prefs-bundle', NEW, NEW, icons=True, prefs_bundle=False)
        wrong_prefs_bundle_version = fixture(tmp, 'wrong-prefs-bundle-version', NEW, NEW, icons=True,
                                             prefs_bundle_version='0.0.1')
        missing_prefs_localization = fixture(tmp, 'missing-prefs-localization', NEW, NEW, icons=True,
                                             prefs_localizations=('en', 'ja'))
        nonfinal_license_link = fixture(tmp, 'nonfinal-license-link', NEW, NEW, icons=True,
                                        prefs_license_link='nonfinal')
        missing_license_link = fixture(tmp, 'missing-license-link', NEW, NEW, icons=True,
                                       prefs_license_link='missing')
        wrong_preferences_key = fixture(tmp, 'wrong-preferences-key', NEW, NEW, preferences_key='WrongKey')
        missing_preferences_dependency = fixture(tmp, 'missing-preferences-dependency', NEW, NEW,
                                                 preferences_dependency=False)
        for deb, legacy, expected in [(new, False, True), (new, True, True),
                                      (missing_ble_helper, False, False),
                                      (missing_icon, False, False), (wrong_preferences_icon, False, False),
                                      (wrong_preferences_name_key, False, False),
                                      (numeric_preferences_auto_caps, False, False),
                                      (inline_preferences_name_label, False, False),
                                      (disabled_preferences_pop_on_return, False, False),
                                      (missing_prefs_bundle, False, False),
                                      (wrong_prefs_bundle_version, False, False),
                                      (missing_prefs_localization, False, False),
                                      (nonfinal_license_link, False, True), (missing_license_link, False, False),
                                      (old, False, False), (old, True, True),
                                      (mismatched, False, False), (mismatched, True, False),
                                      (old_mismatched, True, False),
                                      (missing, False, False), (missing, True, True),
                                      (missing_progress, False, False), (missing_progress, True, False),
                                      (wrong_arch, False, False), (unknown, False, False),
                                      (unknown, True, False),
                                      (missing_preferences, False, False), (missing_preferences, True, False),
                                      (wrong_preferences_key, False, False), (wrong_preferences_key, True, False),
                                      (missing_preferences_dependency, False, False),
                                      (missing_preferences_dependency, True, False)]:
            cmd = [str(ROOT / 'scripts/check-package.sh')]
            if legacy:
                cmd.append('--legacy')
            result = run(*cmd, str(deb), env=env)
            assert (result.returncode == 0) == expected, (deb.name, legacy, result.stdout, result.stderr)
        reject_arm64 = {**env, 'AQ_FIXTURE_REJECT_ARCH': 'arm64'}
        check = str(ROOT / 'scripts/check-package.sh')
        assert run(check, str(new), env=reject_arm64).returncode != 0
        assert run(check, '--legacy', str(old), env=reject_arm64).returncode == 0
        print('Package ID, dual-architecture and documentation fixture checks passed (lipo stubbed).')
        for version in ('0.1.0', '0.1.1', '0.1.2', '0.1.3', '0.1.4', '0.1.5'):
            historical = fixture(tmp, f'historical-{version}', NEW, NEW, version=version,
                                 preferences=False, preferences_dependency=False)
            assert run(check, str(historical), env=env).returncode == 0, version
        for version in ('0.1.6', '0.1.6-1'):
            current = fixture(tmp, f'current-{version}', NEW, NEW, version=version, prefs_bundle=False)
            incomplete = fixture(tmp, f'incomplete-{version}', NEW, NEW, version=version, preferences=False, prefs_bundle=False)
            assert run(check, str(current), env=env).returncode == 0, version
            assert run(check, str(incomplete), env=env).returncode != 0, version
        print('PreferenceLoader requirements and historical package compatibility checks passed.')

        control = (ROOT / 'control').read_text().splitlines()
        relations = [line for line in control if line.startswith(('Conflicts:', 'Replaces:'))]
        assert f'Conflicts: {OLD}' in relations and f'Replaces: {OLD}' in relations, relations
        old_all = fixture(tmp, 'old-all', OLD, OLD, architecture='all')
        new_all = fixture(tmp, 'new-all', NEW, NEW, architecture='all', relations='\n'.join(relations) + '\n',
                          version='0.1.5', preferences=False, preferences_dependency=False)
        install_root = tmp / 'isolated-root'
        admin = install_root / 'var/lib/dpkg'
        admin.mkdir(parents=True)
        (admin / 'status').touch()
        dpkg = ['dpkg', f'--root={install_root}', f'--admindir={admin}', '--force-not-root']
        for args in [('-i', str(old_all)), ('-i', str(new_all))]:
            result = run(*dpkg, *args)
            assert result.returncode == 0, (args, result.stdout, result.stderr)
        assert (install_root / 'var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuick.dylib').read_text() == 'new-all'
        status = (admin / 'status').read_text()
        assert f'Package: {NEW}\nStatus: install ok installed' in status, status
        assert f'Package: {OLD}\nStatus: install ok installed' not in status, status
        result = run(*dpkg, '-r', NEW, OLD)
        assert result.returncode == 0, (result.stdout, result.stderr)
        assert not (install_root / 'var/jb/Library/MobileSubstrate/DynamicLibraries/AirQuick.dylib').exists()
        print('Isolated dpkg old-to-new migration and dual removal passed.')


if __name__ == '__main__':
    main()
