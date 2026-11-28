#!/usr/bin/env python3
"""Run install.sh in /bin/bash with mocked validation, SSH and package installation."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
MOCK = '''#!/usr/bin/env python3
import json, os, pathlib, subprocess, sys
tool = pathlib.Path(sys.argv[0]).name
with open(os.environ['INSTALL_TEST_LOG'], 'a') as log:
    log.write(json.dumps([tool, *sys.argv[1:]]) + '\\n')
if tool == 'ssh':
    sys.exit(subprocess.call([os.environ.get('INSTALL_TEST_REMOTE_SHELL', '/bin/bash'), '-c', sys.argv[-1]]))
sys.exit(json.loads(os.environ['INSTALL_TEST_FAILURES']).get(tool, 0))
'''


def main():
    with tempfile.TemporaryDirectory(prefix='airquick install test ') as directory:
        fixture = Path(directory).resolve()
        scripts = fixture / 'scripts'
        bin_dir = fixture / 'bin'
        scripts.mkdir()
        bin_dir.mkdir()
        shutil.copy2(ROOT / 'scripts/install.sh', scripts / 'install.sh')
        for path in [scripts / 'check-package.sh', *[bin_dir / name for name in ('scp', 'ssh', 'dpkg', 'rm')]]:
            path.write_text(MOCK)
            path.chmod(0o755)
        package = fixture / 'test package.deb'
        package.touch()
        log = fixture / 'calls.jsonl'
        env = {**os.environ, 'PATH': f'{bin_dir}{os.pathsep}{os.environ["PATH"]}',
               'INSTALL_TEST_LOG': str(log), 'SSH_HOST': 'fixture.local', 'SSH_USER': 'fixture', 'SSH_PORT': '12345'}

        def run(legacy=False, failures=None):
            log.write_text('')
            result = subprocess.run(['/bin/bash', str(scripts / 'install.sh'),
                                     *(['--legacy'] if legacy else []), package.name], cwd=fixture,
                                    env={**env, 'INSTALL_TEST_FAILURES': json.dumps(failures or {})},
                                    text=True, capture_output=True)
            calls = [json.loads(line) for line in log.read_text().splitlines()]
            return result, calls

        for legacy in (False, True):
            result, calls = run(legacy)
            assert result.returncode == 0, result.stderr
            assert calls[0] == ['check-package.sh', *(['--legacy'] if legacy else []), str(package)], calls
            remote = calls[1][-1].removeprefix('fixture@fixture.local:')
            assert remote.startswith('/tmp/airquick-') and remote.endswith('.deb'), calls
            assert calls[1] == ['scp', '-P', '12345', str(package), f'fixture@fixture.local:{remote}'], calls
            command = f"dpkg -i '{remote}'; result=$?; rm -f '{remote}'; exit $result"
            assert calls[2:] == [['ssh', '-p', '12345', 'fixture@fixture.local', command],
                                 ['dpkg', '-i', remote], ['rm', '-f', remote]], calls
        for failures, expected, tools in [
            ({'check-package.sh': 7}, 7, ['check-package.sh']),
            ({'scp': 8}, 8, ['check-package.sh', 'scp']),
            ({'dpkg': 9, 'rm': 10}, 9, ['check-package.sh', 'scp', 'ssh', 'dpkg', 'rm']),
            ({'rm': 10}, 0, ['check-package.sh', 'scp', 'ssh', 'dpkg', 'rm']),
        ]:
            result, calls = run(failures=failures)
            assert result.returncode == expected, (failures, result.stderr)
            assert [call[0] for call in calls] == tools, calls
        if shutil.which('zsh'):
            env['INSTALL_TEST_REMOTE_SHELL'] = shutil.which('zsh')
            for failures, expected in (({}, 0), ({'dpkg': 9, 'rm': 10}, 9)):
                result, calls = run(failures=failures)
                assert result.returncode == expected, (result.stderr, calls)
                assert calls[-1][0] == 'rm', calls
    version = subprocess.check_output(['/bin/bash', '--version'], text=True).splitlines()[0]
    print(f'Install argument and error/cleanup checks passed ({version}; SSH mocked).')


if __name__ == '__main__':
    main()
