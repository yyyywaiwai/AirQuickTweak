#!/usr/bin/env python3
import json
import os
import re
import signal
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / 'scripts/collect-ios-diagnostics.py'
PREFIX = 'Nov  1 01:09:03 AirDrop(AirQuickCore)[5306] <Notice>: '


class CollectorTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.dir = Path(self.temp.name)
        self.output = self.dir / 'result.jsonl'

    def run_collector(self, *args, env=None):
        return subprocess.run([sys.executable, str(SCRIPT), '--output', str(self.output), *args],
                              text=True, capture_output=True, env=env, timeout=10)

    def records(self):
        return [json.loads(line) for line in self.output.read_text().splitlines()]

    def test_offline_redacts_and_counts_bad_json(self):
        secret = 'SECRET_PIN_4567'
        uuid = '9349f7f0-bddd-4eea-92d3-682544563fac'
        source = self.dir / 'source.log'
        source.write_text(''.join([
            PREFIX + 'AirQuickDiagnostics: {"event":"ui","seq":3,"class":"AirDropBrowserViewController","navigationClass":"UINavigationController","requestSelector":true,"encoding":"v32@0:8@16@?24","pin":"' + secret + '","extra":"' + uuid + '"}\n',
            PREFIX + 'AirQuickDiagnostics: {"event":"devices","seq":4,"count":2,"deviceName":"' + secret + '"}\n',
            PREFIX + 'AirQuickDiagnostics: {"event":"snapshot_error","seq":7,"reason":"package_status_unreadable"}\n',
            PREFIX + 'AirQuickDiagnostics: {"event":"transfer","seq":5,"direction":"incoming","state":"awaitingConsent","pin":"' + secret + '"}\n',
            PREFIX + 'AirQuickDiagnostics: {"event":"transfer","seq":6,"direction":"outgoing","state":"sending"}\n',
            PREFIX + 'AirQuickDiagnostics: {"event":"ui",\n',
            PREFIX + 'AirQuickDiagnostics: {"event":"not_allowed","secret":"' + secret + '"}\n',
            PREFIX + 'AQBLE-DIAG:cb_disconnect ok=0 code=42 peer=' + uuid + ' name=' + secret + '\n',
            PREFIX + 'AirQuick: receive ask id=' + uuid + '\n',
            PREFIX + 'AirQuick: receive mode enabled=1 name=' + secret + '\n',
            'Nov  1 01:09:03 bluetoothd[2] <Notice>: encryptionStatusChangedCb handle=0xdead status=4803 address=12:34:56:ab:cd:ef pin=' + secret + '\n',
        ]))
        proc = self.run_collector('--input', str(source))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        data = self.output.read_text()
        self.assertNotIn(secret, data)
        self.assertNotIn(uuid, data)
        self.assertNotIn('12:34:56', data)
        self.assertNotIn('0xdead', data)
        records = self.records()
        self.assertEqual(stat.S_IMODE(self.output.stat().st_mode), 0o600)
        self.assertEqual(records[0]['type'], 'header')
        self.assertEqual(records[-1]['parse_errors'], 2)
        self.assertEqual(records[-1]['events_saved'], 9)
        self.assertTrue(any(r.get('event') == 'devices' and r.get('count') == 2 for r in records))
        self.assertTrue(any(r.get('event') == 'snapshot_error' and r.get('reason') == 'package_status_unreadable' for r in records))
        self.assertTrue(any(r.get('event') == 'transfer' and r.get('state') == 'awaitingConsent' for r in records))
        self.assertTrue(any(r.get('event') == 'transfer' and r.get('state') == 'sending' for r in records))
        ui = next(r for r in records if r.get('event') == 'ui')
        self.assertEqual(ui['class'], 'AirDropBrowserViewController')
        self.assertEqual(ui['encoding'], 'v32@0:8@16@?24')
        self.assertEqual(next(r for r in records if r.get('event') == 'encryption_status')['values']['status'], 4803)
        second = self.run_collector('--input', str(source))
        self.assertNotEqual(second.returncode, 0)
        self.assertEqual(self.output.read_text(), data)

    def test_numeric_booleans_and_new_schema(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location('collector', SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        for event, schema in module.DIAG_FIELDS.items():
            for field, kind in schema.items():
                if kind is not bool:
                    continue
                for value in (True, False, 0, 1):
                    cleaned = module.clean_diagnostic({'event': event, field: value})
                    self.assertIs(cleaned[field], bool(value), (event, field, value))
                for value in ('1', 0.0, 1.0, 2, -1, None):
                    self.assertNotIn(field, module.clean_diagnostic({'event': event, field: value}))
        self.assertNotIn('seq', module.clean_diagnostic({'event': 'heartbeat', 'seq': True}))
        self.assertNotIn('missing', module.clean_diagnostic({'event': 'capability', 'missing': False}))
        self.assertEqual(module.clean_diagnostic({'event': 'capability', 'phase': 'consent',
            'stage': 'receiver_api', 'available': 1, 'missing': 0}),
            {'event': 'capability', 'phase': 'consent', 'stage': 'receiver_api', 'available': True, 'missing': 0})
        for event in ('ui', 'framework', 'class', 'method', 'symbol'):
            self.assertEqual(module.clean_diagnostic({'event': event, 'phase': 'periodic'})['phase'], 'periodic')
            self.assertNotIn('phase', module.clean_diagnostic({'event': event, 'phase': 'SECRET'}))
        for version in ('0.1.0', '0.2.0', '0.2.1', '0.2.2', '0.2.3', '0.2.4'):
            self.assertEqual(module.clean_diagnostic({'event': 'environment', 'version': version})['version'], version)
        for name in ('ClassroomKit', 'ClassKit', 'Sharing', 'Network', 'Combine', 'UIKitCore'):
            record = module.clean_diagnostic({'event': 'framework', 'phase': 'initial', 'name': name,
                                              'loaded': 1, 'path': 'SECRET_PATH'})
            self.assertEqual(record, {'event': 'framework', 'phase': 'initial', 'name': name, 'loaded': True})
        self.assertNotIn('name', module.clean_diagnostic({'event': 'framework', 'name': 'SECRET_NAME'}))
        for token in ('t1', 't999999999'):

            self.assertEqual(module.clean_diagnostic({'event': 'transfer', 'localToken': token})['localToken'], token)
        for token in ('t0', 't01', 't1000000000', 'SECRET'):
            self.assertNotIn('localToken', module.clean_diagnostic({'event': 'transfer', 'localToken': token}))

    def test_start_results_are_numeric_and_redacted(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location('collector', SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        for event in ('discovery result', 'advertising result'):
            record = module.parse_line(PREFIX + f'AirQuick: {event} ok=0 code=1 name=SECRET', {'parse_errors': 0})
            self.assertEqual(record['event'], event)
            self.assertEqual(record['values'], {'ok': 0, 'code': 1})

    def test_transfer_progress_permille_is_bounded_and_redacted(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location('collector', SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        for value in (0, 850, 1000):
            record = module.clean_diagnostic({'event': 'transfer', 'progressPermille': value,
                'id': 'PRIVATE_ID', 'pin': 'PRIVATE_PIN', 'name': 'PRIVATE_NAME', 'path': '/PRIVATE_PATH'})
            self.assertEqual(record, {'event': 'transfer', 'progressPermille': value})
        for value in (-1, 1001, 2**63, True, False, 850.0, float('nan'), float('inf'), -float('inf'), '850', None):
            self.assertNotIn('progressPermille', module.clean_diagnostic({'event': 'transfer', 'progressPermille': value}))

    def test_receive_events_are_redacted_and_specific(self):
        secret = '9349f7f0-bddd-4eea-92d3-682544563fac'
        lines = [
            ('p2p phase phase=-1', 'p2p phase', {'phase': -1}),
            ('p2p failure phase=5 site=123', 'p2p failure', {'phase': 5, 'site': 123}),
            ('incoming terminal reason=cancel_timeout', 'incoming terminal', {'reason': 'cancel_timeout'}),
            ('incoming frame error stage=waitingForUserConsent reason=protocol_other', 'incoming frame error', {'stage': 'waitingForUserConsent', 'reason': 'protocol_other'}),
            ('receive consent invalidID', 'receive consent invalidID', {}),
            ('receive consent duplicate id=' + secret, 'receive consent duplicate', {}),
            ('receive consent id=' + secret + ' classPresent=1 metadataValid=0', 'receive consent', {'classPresent': 1, 'metadataValid': 0}),
            ('receive native create id=' + secret + ' created=1 hasNativeID=0', 'receive native create', {'created': 1, 'hasNativeID': 0}),
            ('receive ask id=' + secret + ' serverPresent=1 queuePresent=0', 'receive ask', {'serverPresent': 1, 'queuePresent': 0}),
            ('receive ask invalid destination id=' + secret + ' state=1', 'receive ask invalid destination', {'state': 1}),
            ('receive queue-entry id=' + secret + ' state=2', 'receive queue-entry', {'state': 2}),
            ('receive queue-entry id=' + secret + ' state=4 accepted=1 askReady=0 responded=0 destinationPresent=0', 'receive queue-entry', {'state': 4, 'accepted': 1, 'askReady': 0, 'responded': 0, 'destinationPresent': 0}),
            ('receive completion id=' + secret + ' state=2 success=0 hasError=1', 'receive completion', {'state': 2, 'success': 0, 'hasError': 1}),
            ('receive call-returned id=' + secret + ' state=2', 'receive call-returned', {'state': 2}),
            ('receive update failed id=' + secret + ' state=2 success=0 errorCode=-5', 'receive update failed', {'state': 2, 'success': 0, 'errorCode': -5}),
            ('native receive response nativeID=' + secret + ' accepted=0 reason=2', 'native receive response', {'accepted': 0, 'reason': 2}),
            ('native receive cancel too-late=1', 'native receive cancel too-late', {}),
            ('receive server init captured=1', 'receive server init', {'captured': 1}),
            ('receive server activate captured=1', 'receive server activate', {'captured': 1}),
            ('receive hook install classPresent=1 fallbackInstalled=1', 'receive hook install', {'classPresent': 1, 'fallbackInstalled': 1}),
            ('receive duplicate native identifier rejected', 'receive duplicate native identifier rejected', {}),
            ('native sharing classes unavailable', 'native sharing classes unavailable', {}),
            ('AirDrop browser classes unavailable', 'AirDrop browser classes unavailable', {}),
            ('selection route=subject consumed=1 main=1', 'selection route=subject', {'consumed': 1, 'main': 1}),
        ]
        source = self.dir / 'receive.log'
        source.write_text(''.join(PREFIX + 'AirQuick: ' + line + ' pin=4567 name=SECRET_NAME path=/SECRET_PATH error=SECRET_ERROR\n' for line, _, _ in lines))
        self.assertEqual(self.run_collector('--input', str(source)).returncode, 0)
        data = self.output.read_text()
        for private in (secret, '4567', 'SECRET_NAME', 'SECRET_PATH', 'SECRET_ERROR'):
            self.assertNotIn(private, data)
        actual = self.records()[1:-1]
        self.assertEqual(len(actual), len(lines))
        for record, (_, event, values) in zip(actual, lines):
            self.assertEqual(record['event'], event)
            self.assertEqual(record['values'], values)

    def test_incoming_failure_allowlist_matches_producer_and_rejects_raw_errors(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location('collector', SCRIPT)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        source = (ROOT / 'AirQuickCore/Sources/AirQuickCore/AQNearbyBridge.swift').read_text()
        function = re.search(r'(?s)func AQSafeIncomingError.*?\n}\n', source).group()
        self.assertEqual(module.INCOMING_REASONS, set(re.findall(r'return "([A-Za-z0-9_]+)"', function)))
        objc = (ROOT / 'diagnostics/Filter.m').read_text()
        for name, values in (('incomingReasons', module.INCOMING_REASONS), ('incomingStages', module.INCOMING_STAGES)):
            literal = re.search(name + r' = \[NSSet setWithArray:\[@"([^"]+)"', objc).group(1)
            self.assertEqual(set(literal.split()), values)
        for reason in module.INCOMING_REASONS:
            record = module.parse_line(PREFIX + 'AirQuick: incoming terminal reason=' + reason, {})
            self.assertEqual(record['values'], {'reason': reason})
        for stage in module.INCOMING_STAGES:
            record = module.parse_line(PREFIX + 'AirQuick: incoming frame error stage=' + stage + ' reason=other', {})
            self.assertEqual(record['values'], {'stage': stage, 'reason': 'other'})
        for bad in ('SECRET', 'input_output/SECRET', 'input_output.SECRET', 'input_output=SECRET', 'input_outputSECRET', '"input_output"'):
            record = module.parse_line(PREFIX + 'AirQuick: incoming frame error stage=' + bad + ' reason=' + bad, {})
            self.assertEqual(record['values'], {})
        record = module.parse_line(PREFIX + 'AirQuick: incoming terminal reason=none stage=receivingFiles', {})
        self.assertEqual(record['values'], {'reason': 'none'})

    def test_missing_input_reports_error(self):
        proc = self.run_collector('--input', str(self.dir / 'missing'))
        self.assertNotEqual(proc.returncode, 0)
        self.assertTrue(self.records()[-1]['tool_error'])

    def test_companion_schema_and_source_counts(self):
        records = [
            {'event': 'environment', 'seq': 1, 'model': 'iPhone10,1', 'os': '16.7.9',
             'build': '20H348', 'arch': 'arm64', 'rootlessLayoutPresent': True, 'version': '0.1.0'},
            {'event': 'image', 'seq': 2, 'name': 'AirQuickCore', 'loaded': True,
             'statSucceeded': False, 'sha256': 'unavailable', 'hashSource': 'disk'},
            {'event': 'mode', 'seq': 3, 'type': 'NSString', 'value': 'Everyone',
             'synchronized': True, 'elapsedMs': 2, 'bridgePresent': True},
            {'event': 'method', 'seq': 4, 'class': 'SFAirDropBrowser', 'selector': '_people',
             'present': True, 'encoding': '@"NSMutableArray"'},
            {'event': 'snapshot_error', 'seq': 5, 'reason': 'preferences_pending'},
            {'event': 'transfer', 'seq': 6, 'direction': 'incoming', 'state': 'receiving'},
        ]
        source = self.dir / 'source.log'
        source.write_text(''.join(PREFIX + 'AirQuickDiagnostics: ' + json.dumps(r) + '\n' for r in records))
        proc = self.run_collector('--input', str(source))
        self.assertEqual(proc.returncode, 0, proc.stderr)
        saved = self.records()
        for expected, actual in zip(records, saved[1:-1]):
            for key, value in expected.items():
                self.assertEqual(actual[key], value)
        self.assertEqual(saved[-1]['sources'], {'diagnostic': 6})

    def test_usb_stderr_and_error_status_are_not_saved(self):
        tool = self.dir / 'idevicesyslog'
        tool.write_text('#!/bin/sh\necho "sensitive STDERR PIN 7234" >&2\necho "Nov  1 01:09:03 AirDrop[5] <Notice>: AQBLE-DIAG:cb_connect ok=0 code=7"\nexit 7\n')
        tool.chmod(0o755)
        env = dict(os.environ, PATH=str(self.dir) + os.pathsep + os.environ.get('PATH', ''))
        proc = self.run_collector('--udid', 'secret-device-id', env=env)
        self.assertNotEqual(proc.returncode, 0)
        data = self.output.read_text()
        self.assertNotIn('7234', data)
        self.assertNotIn('secret-device-id', data)
        records = self.records()
        self.assertGreater(records[-1]['stderr_bytes'], 0)
        self.assertEqual(records[-1]['exit_status'], 7)
        self.assertTrue(records[-1]['tool_error'])
        self.assertTrue(any(r.get('event') == 'cb_connect' for r in records))

    def test_usb_timeout(self):
        tool = self.dir / 'idevicesyslog'
        tool.write_text('#!/bin/sh\nexec sleep 3\n')
        tool.chmod(0o755)
        env = dict(os.environ, PATH=str(self.dir) + os.pathsep + os.environ.get('PATH', ''))
        proc = self.run_collector('--seconds', '0.1', env=env)
        self.assertEqual(proc.returncode, 0)
        self.assertTrue(self.records()[-1]['timed_out'])
        self.assertFalse(self.records()[-1]['tool_error'])

    def test_usb_interrupt_writes_footer(self):
        tool = self.dir / 'idevicesyslog'
        tool.write_text('#!/bin/sh\nexec sleep 3\n')
        tool.chmod(0o755)
        env = dict(os.environ, PATH=str(self.dir) + os.pathsep + os.environ.get('PATH', ''))
        proc = subprocess.Popen([sys.executable, str(SCRIPT), '--output', str(self.output)], env=env)
        deadline = time.monotonic() + 3
        while not self.output.exists() and time.monotonic() < deadline:
            time.sleep(0.02)
        time.sleep(0.1)
        proc.send_signal(signal.SIGINT)
        self.assertEqual(proc.wait(timeout=5), 0)
        self.assertTrue(self.records()[-1]['interrupted'])

if __name__ == '__main__':
    unittest.main()
