#!/usr/bin/env python3
"""Check the shared light icon references and PreferenceLoader PNG sizes."""
import plistlib
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DIRECTORY = ROOT / 'layout/Library/PreferenceLoader/Preferences'


def main():
    preferences = plistlib.loads((DIRECTORY / 'AirQuick.plist').read_bytes())
    assert preferences['entry']['icon'] == 'AirQuick.png'
    control = (ROOT / 'control').read_text().splitlines()
    assert 'Icon: file:///var/jb/Library/PreferenceLoader/Preferences/AirQuick@3x.png' in control
    for suffix, size in (('', 29), ('@2x', 58), ('@3x', 87)):
        data = (DIRECTORY / f'AirQuick{suffix}.png').read_bytes()
        assert data[:8] == b'\x89PNG\r\n\x1a\n'
        assert data[12:16] == b'IHDR'
        assert struct.unpack('>II', data[16:24]) == (size, size)
    print('Package and PreferenceLoader light icon references and 1x/2x/3x dimensions passed.')


if __name__ == '__main__':
    main()
