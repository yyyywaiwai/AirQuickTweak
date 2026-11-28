#!/usr/bin/env python3
"""Check the bundle-free PreferenceLoader entry and its runtime preference contract."""
import plistlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLIST = ROOT / 'layout/Library/PreferenceLoader/Preferences/AirQuick.plist'


def main():
    with PLIST.open('rb') as source:
        preferences = plistlib.load(source)
    assert preferences['title'] == 'AirQuick'
    assert preferences['entry'] == {'cell': 'PSLinkCell', 'label': 'AirQuick', 'icon': 'AirQuick.png'}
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
    depends = next(line for line in (ROOT / 'control').read_text().splitlines()
                   if line.startswith('Depends: '))
    assert 'preferenceloader' in [dependency.strip().split()[0]
                                 for dependency in depends.removeprefix('Depends: ').split(',')]
    print('PreferenceLoader icon, default-off switch, Quick Share name and dependency checks passed.')


if __name__ == '__main__':
    main()
