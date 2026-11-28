#!/usr/bin/env python3
"""Check the PreferenceLoader entry, PreferenceBundle metadata, and runtime preference contract."""
import plistlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENTRY_PLIST = ROOT / 'layout/Library/PreferenceLoader/Preferences/AirQuick.plist'
PREFS_RESOURCES = ROOT / 'Sources/AirQuickPrefs/Resources'
ROOT_PLIST = PREFS_RESOURCES / 'Root.plist'
INFO_PLIST = PREFS_RESOURCES / 'Info.plist'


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
    control = (ROOT / 'control').read_text().splitlines()
    assert 'Icon: file:///var/jb/Library/PreferenceLoader/Preferences/AirQuick@3x.png' in control
    depends = next(line for line in control if line.startswith('Depends: '))
    assert 'preferenceloader' in [dependency.strip().split()[0]
                                 for dependency in depends.removeprefix('Depends: ').split(',')]
    print('PreferenceLoader entry, PreferenceBundle metadata, switch, Quick Share name and dependency checks passed.')


if __name__ == '__main__':
    main()
