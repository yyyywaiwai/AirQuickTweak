#!/usr/bin/env python3
"""Exercise the iOS 15 Bluetooth TCC helper against a disposable SQLite DB."""
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = """CREATE TABLE access (
  service TEXT NOT NULL, client TEXT NOT NULL, client_type INTEGER NOT NULL,
  auth_value INTEGER NOT NULL, auth_reason INTEGER NOT NULL,
  auth_version INTEGER NOT NULL, csreq BLOB, policy_id INTEGER,
  indirect_object_identifier_type INTEGER,
  indirect_object_identifier TEXT NOT NULL DEFAULT 'UNUSED',
  indirect_object_code_identity BLOB, flags INTEGER,
  last_modified INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
  PRIMARY KEY(service,client,client_type,indirect_object_identifier)
)"""
SERVICE = 'kTCCServiceBluetoothAlways'
CLIENT = 'com.apple.Sharing.AirDrop'


def main():
    with tempfile.TemporaryDirectory(prefix='airquick-ble-permission-') as directory:
        root = Path(directory)
        executable = root / 'AirQuickBLEPermission'
        subprocess.run(['clang', '-std=c11', '-Wall', '-Wextra', '-Werror',
                        '-DAQ_PERMISSION_TEST', str(ROOT / 'Sources/AirQuickBLEPermission/main.c'),
                        '-lsqlite3', '-o', str(executable)], check=True)
        db_path = root / 'TCC.db'
        marker_dir = root / 'AirQuick'
        marker = marker_dir / 'ble-permission-owned'
        env = {**os.environ, 'AQ_TEST_DB': str(db_path),
               'AQ_TEST_MARKER_DIR': str(marker_dir), 'AQ_TEST_MARKER': str(marker)}
        db = sqlite3.connect(db_path)
        db.execute(SCHEMA)
        db.commit()

        def run(command, expected, success=True):
            result = subprocess.run([str(executable), command], env=env, capture_output=True, text=True)
            assert (result.returncode == 0) == success, (command, result)
            assert result.stdout.strip() == expected, (command, result)

        def row():
            return db.execute('SELECT auth_value,auth_reason,auth_version,csreq,flags FROM access '
                              'WHERE service=? AND client=?', (SERVICE, CLIENT)).fetchone()

        run('grant', 'granted')
        assert row() == (2, 4, 1, None, 0) and marker.read_text() == 'owned\n'
        run('grant', 'existing')
        assert row() == (2, 4, 1, None, 0)
        run('revoke', 'revoked')
        assert row() is None and not marker.exists()

        db.execute('INSERT INTO access(service,client,client_type,auth_value,auth_reason,auth_version) '
                   'VALUES(?,?,0,0,3,1)', (SERVICE, CLIENT))
        db.commit()
        run('grant', 'existing')
        run('revoke', 'unowned')
        assert row() == (0, 3, 1, None, None)
        db.execute('DELETE FROM access')
        db.commit()

        run('grant', 'granted')
        db.execute('UPDATE access SET auth_value=0 WHERE service=? AND client=?', (SERVICE, CLIENT))
        db.commit()
        run('revoke', 'preserved')
        assert row() == (0, 4, 1, None, 0) and not marker.exists()
        db.execute('DELETE FROM access')
        db.commit()

        run('grant', 'granted')
        db.execute('DELETE FROM access')
        db.commit()
        run('grant', 'removed-externally')
        assert row() is None and marker.exists()
        run('revoke', 'preserved')
        assert not marker.exists()

        marker.write_text('pending\n')
        run('grant', 'granted')
        assert row() == (2, 4, 1, None, 0) and marker.read_text() == 'owned\n'
        run('revoke', 'revoked')
        marker.write_text('invalid\n')
        run('grant', '', success=False)
        assert row() is None
    print('iOS 15 Bluetooth grant ownership, idempotence and rollback checks passed (SQLite fixture).')


if __name__ == '__main__':
    main()
