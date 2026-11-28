#!/usr/bin/env python3
"""Run the package postinst with fixture paths and mocked device commands."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
MOCK = '''#!/usr/bin/env python3
import json, os, pathlib, sys
tool = pathlib.Path(sys.argv[0]).name
with open(os.environ['POSTINST_TEST_LOG'], 'a') as log:
    log.write(json.dumps([tool, *sys.argv[1:]]) + '\\n')
if tool == 'ldid':
    print('CDHash=' + 'a' * 40)
if tool == 'uname':
    print(os.environ['POSTINST_TEST_UNAME'])
if tool == 'AirQuickBLEPermission':
    print(os.environ['POSTINST_TEST_BLE_RESULT'])
sys.exit(json.loads(os.environ['POSTINST_TEST_FAILURES']).get(tool, 0))
'''


def main():
    with tempfile.TemporaryDirectory(prefix='airquick-postinst-') as directory:
        fixture = Path(directory)
        jailbreak = fixture / 'jb'
        tools = [jailbreak / 'usr/bin/ldid', jailbreak / 'basebin/jbctl',
                 jailbreak / 'usr/bin/killall', jailbreak / 'usr/libexec/AirQuickBLEPermission',
                 fixture / 'bin/launchctl', fixture / 'bin/uname']
        for path in tools:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(MOCK)
            path.chmod(0o755)
        postinst = fixture / 'postinst'
        postinst.write_text((ROOT / 'layout/DEBIAN/postinst').read_text().replace('/var/jb', str(jailbreak)))
        prerm = fixture / 'prerm'
        prerm.write_text((ROOT / 'layout/DEBIAN/prerm').read_text().replace('/var/jb', str(jailbreak)))
        log = fixture / 'calls.jsonl'
        env = {**os.environ, 'PATH': f'{fixture / "bin"}{os.pathsep}{os.environ["PATH"]}',
               'POSTINST_TEST_LOG': str(log)}

        def run(script, arguments, release='21.6.0', ble_result='granted', failures=None):
            log.write_text('')
            result = subprocess.run(['/bin/sh', str(script), *arguments],
                                    env={**env, 'POSTINST_TEST_UNAME': release,
                                         'POSTINST_TEST_BLE_RESULT': ble_result,
                                         'POSTINST_TEST_FAILURES': json.dumps(failures or {})},
                                    capture_output=True, text=True)
            return result, [json.loads(line) for line in log.read_text().splitlines()]

        expected = [
            ['ldid', '-h', str(jailbreak / 'usr/libexec/AirQuickWiFiHelper')],
            ['jbctl', 'trustcache', 'add', 'a' * 40],
            ['uname', '-r'],
            ['ldid', '-h', str(jailbreak / 'usr/libexec/AirQuickBLEPermission')],
            ['jbctl', 'trustcache', 'add', 'a' * 40],
            ['AirQuickBLEPermission', 'grant'],
            ['killall', '-TERM', 'tccd'],
            ['launchctl', 'bootout', 'system/com.yyyywaiwai.airquick.wifi-helper'],
            ['launchctl', 'bootstrap', 'system',
             str(jailbreak / 'Library/LaunchDaemons/com.yyyywaiwai.airquick.wifi-helper.plist')],
            ['killall', '-TERM', 'sharingd', 'AirDrop'],
        ]
        for failures in ({}, {'killall': 1}):
            result, calls = run(postinst, ['configure', '0.1.14'], failures=failures)
            assert result.returncode == 0, result.stderr
            assert calls == expected, calls
        result, calls = run(postinst, ['configure'], ble_result='existing')
        assert result.returncode == 0 and calls == [c for c in expected if c != ['killall', '-TERM', 'tccd']]
        result, calls = run(postinst, ['configure'], release='22.0.0')
        assert result.returncode == 0 and calls == expected[:3] + expected[7:]
        for failures, last, code in [({'jbctl': 7}, 2, 7),
                                     ({'AirQuickBLEPermission': 9}, 6, 9),
                                     ({'launchctl': 8}, 9, 8)]:
            result, calls = run(postinst, ['configure'], failures=failures)
            assert result.returncode == code, result.stderr
            assert calls == expected[:last], calls
        for arguments in ([], ['abort-upgrade', '0.1.9'], ['abort-remove']):
            result, calls = run(postinst, arguments)
            assert result.returncode == 0 and not calls, (result.stderr, calls)

        result, calls = run(prerm, ['remove'], ble_result='revoked')
        assert result.returncode == 0 and calls == [
            ['uname', '-r'], ['AirQuickBLEPermission', 'revoke'],
            ['killall', '-TERM', 'tccd', 'AirDrop'],
            ['launchctl', 'bootout', 'system/com.yyyywaiwai.airquick.wifi-helper']]
        result, calls = run(prerm, ['remove'], ble_result='preserved')
        assert result.returncode == 0 and calls == [
            ['uname', '-r'], ['AirQuickBLEPermission', 'revoke'],
            ['launchctl', 'bootout', 'system/com.yyyywaiwai.airquick.wifi-helper']]
        result, calls = run(prerm, ['remove'], release='22.0.0')
        assert result.returncode == 0 and calls == [
            ['uname', '-r'], ['launchctl', 'bootout', 'system/com.yyyywaiwai.airquick.wifi-helper']]
        result, calls = run(prerm, ['upgrade', '0.1.16'])
        assert result.returncode == 0 and calls == [
            ['launchctl', 'bootout', 'system/com.yyyywaiwai.airquick.wifi-helper']]
        result, calls = run(prerm, ['upgrade', '0.1.14'], ble_result='revoked')
        assert result.returncode == 0 and calls == [
            ['uname', '-r'], ['AirQuickBLEPermission', 'revoke'],
            ['killall', '-TERM', 'tccd', 'AirDrop'],
            ['launchctl', 'bootout', 'system/com.yyyywaiwai.airquick.wifi-helper']]
    print('Postinst/prerm iOS 15 grant, rollback, reload and failure checks passed (device commands mocked).')


if __name__ == '__main__':
    main()
