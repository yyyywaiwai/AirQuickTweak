#!/usr/bin/env python3
"""Check the PreferenceLoader entry, PreferenceBundle metadata, and runtime preference contract."""
import plistlib
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENTRY_PLIST = ROOT / 'layout/Library/PreferenceLoader/Preferences/AirQuick.plist'
PREFS_RESOURCES = ROOT / 'Sources/AirQuickPrefs/Resources'
ROOT_PLIST = PREFS_RESOURCES / 'Root.plist'
INFO_PLIST = PREFS_RESOURCES / 'Info.plist'
PREFS_SOURCES = ROOT / 'Sources/AirQuickPrefs'
LOCALIZATIONS = ('en', 'ja', 'zh-Hans')
LOCALIZED_ITEM_KEYS = ('label', 'footerText', 'placeholder')
LOCALIZED_LITERAL = re.compile(r'AQLocalizedString\(@"((?:[^"\\]|\\.)*)"\)')


def load_strings(path):
    """Parse a .strings table the way the package build does (plutil), whatever its on-disk format."""
    result = subprocess.run(['plutil', '-convert', 'xml1', '-o', '-', str(path)], stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE)
    assert result.returncode == 0, (path, result.stdout, result.stderr)
    table = plistlib.loads(result.stdout)
    assert isinstance(table, dict), path
    return table


def localized_keys(preferences):
    """Every string the settings UI shows: Root.plist item texts plus the literals localized in code."""
    keys = {item[key] for item in preferences['items'] for key in LOCALIZED_ITEM_KEYS if item.get(key)}
    sources = sorted(PREFS_SOURCES.glob('*.m'))
    assert sources, PREFS_SOURCES
    for source in sources:
        text = source.read_text(encoding='utf-8')
        literals = LOCALIZED_LITERAL.findall(text)
        # A call this pattern cannot read (split or concatenated literal) would silently escape the check.
        assert len(literals) == text.count('AQLocalizedString(@'), source
        for literal in literals:
            assert '\\' not in literal, (source, literal)
            keys.add(literal)
    return keys


def main():
    with ENTRY_PLIST.open('rb') as source:
        entry_plist = plistlib.load(source)
    assert entry_plist == {
        'entry': {
            'bundle': 'AirQuickPrefs',
            'cell': 'PSLinkCell',
            'detail': 'AQRootListController',
            'icon': 'AirQuick.png',
            'isController': True,
            'label': 'AirQuick',
        }
    }
    assert type(entry_plist['entry']['isController']) is bool

    with INFO_PLIST.open('rb') as source:
        info = plistlib.load(source)
    assert info['CFBundleExecutable'] == 'AirQuickPrefs'
    assert info['CFBundleIdentifier'] == 'com.yyyywaiwai.airquick.prefs'
    assert info['NSPrincipalClass'] == 'AQRootListController'
    assert info['CFBundleDevelopmentRegion'] == 'en'

    with ROOT_PLIST.open('rb') as source:
        preferences = plistlib.load(source)
    assert preferences['title'] == 'AirQuick'
    switches = [item for item in preferences['items'] if item['cell'] == 'PSSwitchCell']
    assert switches == [{
        'cell': 'PSSwitchCell',
        'label': 'Disable 10min restrictions',
        'default': False,
        'defaults': 'com.yyyywaiwai.airquick',
        'key': 'DisableEveryoneTimeout',
        'PostNotification': 'com.yyyywaiwai.airquick/preferences-changed',
    }]
    assert type(switches[0]['default']) is bool
    assert preferences['items'][2]['cell'] == 'PSGroupCell'
    assert preferences['items'][2]['label'] == 'Quick Share device name'
    fields = [item for item in preferences['items'] if item['cell'] == 'PSEditTextCell']
    assert fields == [{
        'cell': 'PSEditTextCell',
        'label': '',
        'placeholder': 'System device name',
        'default': '',
        'defaults': 'com.yyyywaiwai.airquick',
        'key': 'QuickShareDeviceName',
        'noAutoCorrect': True,
        'autoCaps': 'none',
        'textFieldShouldPopOnReturn': True,
        'PostNotification': 'com.yyyywaiwai.airquick/preferences-changed',
    }]
    assert type(fields[0]['textFieldShouldPopOnReturn']) is bool
    assert preferences['items'][-2] == {'cell': 'PSGroupCell'}
    assert preferences['items'][-1] == {
        'cell': 'PSLinkCell',
        'label': 'Third-party licenses',
        'detail': 'AQLicensesListController',
    }

    expected_keys = localized_keys(preferences)
    assert 'Third-party licenses' in expected_keys and 'This file could not be read.' in expected_keys, expected_keys
    for language in LOCALIZATIONS:
        path = PREFS_RESOURCES / f'{language}.lproj' / 'Root.strings'
        assert path.is_file(), path
        table = load_strings(path)
        assert set(table) == expected_keys, (language, sorted(set(table) ^ expected_keys))
        for key, value in table.items():
            assert isinstance(value, str) and value.strip(), (language, key)
            if language == 'en':
                assert value == key, (language, key, value)
            else:
                assert value != key, (language, key)
    control = (ROOT / 'control').read_text().splitlines()
    assert 'Icon: file:///var/jb/Library/PreferenceLoader/Preferences/AirQuick@3x.png' in control
    depends = next(line for line in control if line.startswith('Depends: '))
    assert 'preferenceloader' in [dependency.strip().split()[0]
                                 for dependency in depends.removeprefix('Depends: ').split(',')]
    print('PreferenceLoader entry, PreferenceBundle metadata, switch, Quick Share name, license link, '
          'localization tables and dependency checks passed.')


if __name__ == '__main__':
    main()
