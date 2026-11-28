#!/usr/bin/env python3
"""Check the shared light icon references, PreferenceLoader PNG sizes, and header icon sizes."""
import plistlib
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DIRECTORY = ROOT / 'layout/Library/PreferenceLoader/Preferences'
HEADER_DIRECTORY = ROOT / 'Sources/AirQuickPrefs/Resources'


def check_png_sizes(directory, stem, expected_sizes):
    for suffix, size in expected_sizes:
        data = (directory / f'{stem}{suffix}.png').read_bytes()
        assert data[:8] == b'\x89PNG\r\n\x1a\n'
        assert data[12:16] == b'IHDR'
        assert struct.unpack('>II', data[16:24]) == (size, size)


def main():
    preferences = plistlib.loads((DIRECTORY / 'AirQuick.plist').read_bytes())
    assert preferences['entry']['icon'] == 'AirQuick.png'
    control = (ROOT / 'control').read_text().splitlines()
    assert 'Icon: file:///var/jb/Library/PreferenceLoader/Preferences/AirQuick@3x.png' in control
    check_png_sizes(DIRECTORY, 'AirQuick', (('', 29), ('@2x', 58), ('@3x', 87)))
    check_png_sizes(HEADER_DIRECTORY, 'AirQuick', (('', 29), ('@2x', 58), ('@3x', 87)))
    check_png_sizes(HEADER_DIRECTORY, 'HeaderIcon', (('', 76), ('@2x', 152), ('@3x', 228)))
    for suffix in ('', '@2x', '@3x'):
        assert (DIRECTORY / f'AirQuick{suffix}.png').read_bytes() == (HEADER_DIRECTORY / f'AirQuick{suffix}.png').read_bytes()
    print('Package, PreferenceLoader, and PreferenceBundle header icon 1x/2x/3x dimensions passed.')


if __name__ == '__main__':
    main()
