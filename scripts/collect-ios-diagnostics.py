#!/usr/bin/env python3
"""Collect a deliberately allowlisted, redacted iOS diagnostic JSONL stream."""
import argparse
import datetime
import json
import os
import re
import selectors
import subprocess
import sys
import time

BLE_EVENTS = set('''advertising_started cb_characteristics cb_connect cb_connect_request cb_disconnect cb_read cb_services central_state gatt_client gatt_discovery_complete gatt_fetch gatt_filtered_request gatt_hash gatt_missing_characteristic gatt_parse gatt_parsed gatt_prereq gatt_queued gatt_read_complete gatt_service_added gatt_service_matches gatt_slot gatt_unfiltered_request gatt_unfiltered_result header header_bloom l2cap_cache l2cap_fetch l2cap_flags l2cap_open l2cap_open_start l2cap_reply pcp pcp_hash peripheral_state scan_callback scan_snapshot scan_start sdk_log_filter'''.split())
BLE_KEYS = set('''ok code state authorization scanning count fef3 fef3_count data_key fef3_data fef3_data_count data_length length slots slot present match valid version fast psm_nonzero extended usable timeout framed command strategy min enabled refactor gate requested_match uuid_length'''.split())
INCOMING_REASONS = set('''none other ukey2 input_output cancel_user_rejected cancel_user_canceled cancel_no_space cancel_unsupported cancel_timeout missing_connection_endpoint missing_client_init missing_client_finish missing_client_public_key missing_paired_encryption missing_paired_result missing_introduction missing_response_status missing_payload_header missing_payload_chunk missing_payload_size missing_field_other transfer_interrupted packet_length payload_size payload_count payload_chunk payload_truncated authentication encrypted_message decryption file_metadata file_count text_size file_before_consent file_size_changed file_size_overrun file_truncated url_payload url_metadata mixed_content bytes_payload response_status endpoint_length endpoint_encoding p256_coordinates sequence_exhausted encryption_state encryption_failed unexpected_frame sequence_mismatch unknown_file_payload file_offset protocol_other'''.split())
INCOMING_STAGES = set('''initial receivedConnectionRequest sentUkeyServerInit receivedUkeyClientFinish sentConnectionResponse sentPairedKeyResult receivedPairedKeyResult waitingForUserConsent receivingFiles disconnected'''.split())
AIRQUICK = {
    'p2p phase': ('p2p phase', {'phase'}),
    'p2p failure': ('p2p failure', {'phase', 'site'}),
    'receive consent invalidID': ('receive consent invalidID', set()),
    'receive consent duplicate': ('receive consent duplicate', set()),
    'receive consent id=': ('receive consent', {'classPresent', 'metadataValid'}),
    'receive native create id=': ('receive native create', {'created', 'hasNativeID'}),
    'receive ask invalid destination': ('receive ask invalid destination', {'state'}),
    'receive ask id=': ('receive ask', {'serverPresent', 'queuePresent'}),
    'receive queue-entry id=': ('receive queue-entry', {'state', 'accepted', 'askReady', 'responded', 'destinationPresent'}),
    'receive completion id=': ('receive completion', {'state', 'success', 'hasError'}),
    'receive call-returned id=': ('receive call-returned', {'state'}),
    'receive update failed id=': ('receive update failed', {'state', 'success', 'errorCode'}),
    'receive invalidate-before id=': ('receive invalidate-before', set()),
    'receive invalidate-after id=': ('receive invalidate-after', set()),
    'receive duplicate native identifier rejected': ('receive duplicate native identifier rejected', set()),
    'native receive manager unavailable': ('native receive manager unavailable', set()),
    'native receive response nativeID=': ('native receive response', {'accepted', 'reason'}),
    'native receive cancel too-late=1': ('native receive cancel too-late', set()),
    'receive server init': ('receive server init', {'captured'}),
    'receive server activate': ('receive server activate', {'captured'}),
    'native sharing classes unavailable': ('native sharing classes unavailable', set()),
    'AirDrop browser classes unavailable': ('AirDrop browser classes unavailable', set()),
    'available-nodes handler signature unavailable': ('available-nodes handler signature unavailable', set()),
    'transfer handler signature unavailable': ('transfer handler signature unavailable', set()),
    'modern terminal decoration failed': ('modern terminal decoration failed', set()),
    'modern selection was not on main; discarded': ('modern selection was not on main; discarded', set()),
    'modern appearance was not on main': ('modern appearance was not on main', set()),
    'item request': ('item request', {'origin', 'phase', 'callback', 'present'}),
    'item cache': ('item cache', {'match', 'inspectable', 'type', 'metadata', 'previews', 'thumbnail', 'attachment', 'promise', 'category', 'ready'}),
    'modern terminal state=': ('modern terminal', {'state', 'cancelled'}),
    'modern send start': ('modern send start', {'items', 'text'}),
    'modern item request start': ('modern item request start', set()),
    'modern item providers=': ('modern item providers', {'providers'}),
    'modern disappearing': ('modern disappearing', {'main', 'dismissing', 'moving', 'parent'}),
    'outgoing selection': ('outgoing selection', {'active', 'known', 'busy'}),
    'outgoing native node cancel': ('outgoing native node cancel', {'first'}),
    'outgoing event state=': ('outgoing event', {'tracked', 'active'}),
    'stale synthetic selection': ('stale synthetic selection', set()),
    'unsupported or unreadable items': ('unsupported or unreadable items', set()),
    'receive mode': ('receive mode', {'enabled'}),
    'receive hook install': ('receive hook install', {'classPresent', 'fallbackInstalled'}),
    'selection route=subject': ('selection route=subject', {'enabled', 'consumed', 'main'}),
    'node send gate': ('node send gate', {'installed'}),
    'node send gate preflight failed': ('node send gate preflight failed', set()),
    'controller send gate': ('controller send gate', {'installed'}),
    'controller send gate preflight failed': ('controller send gate preflight failed', set()),
    'backend': ('backend', {'p2p_requested', 'available'}),
    'discovery result': ('discovery result', {'ok', 'code'}),
    'advertising result': ('advertising result', {'ok', 'code'}),
    'modern discovery': ('modern discovery', {'running', 'ready', 'candidates'}),
    'modern browser queue registered': ('modern browser queue registered', set()),
    'modern browser state handler registrations': ('modern browser state handler', {'registrations'}),
    'modern browser state': ('modern browser', {'state'}),
    'modern browser start': ('modern browser start', set()),
    'modern browser cancel': ('modern browser cancel', set()),
}
BT_EVENTS = {
    'encryptionStatusChangedCb': 'encryption_status',
    'TS_LE_EncryptionCompleteCb': 'encryption_complete',
    'LE_ReadRemoteVersionInformationComplete': 'remote_version_complete',
    'linkReady': 'link_ready',
    'Device disconnected without being ready': 'disconnected_before_ready',
    'Retrying connection': 'retrying_connection',
    'Retrying the connection attempt': 'retrying_connection',
    'Outgoing LE Connection complete': 'outgoing_le_complete',
}
PREFIX = re.compile(r'^(?P<timestamp>[A-Z][a-z]{2}\s+\d{1,2} \d\d:\d\d:\d\d) (?P<process>AirDrop|sharingd|bluetoothd|SpringBoard|ReportCrash)(?:\([^\n)]*\))?\[(?P<pid>\d+)\] <[^>]*>:\s*')
NUMBERS = re.compile(r'\b([A-Za-z][A-Za-z0-9_]*)\s*[=:]\s*(-?\d+)(?![\w.])')
BT_NUMBERS = re.compile(r'\b(status|code|reason|linkReady)\s*(?:[=:]\s*|\s+)(-?\d+)(?![\w.])', re.I)

# String fields are restricted to known diagnostic categories and runtime syntax.
DIAG_FIELDS = {
    'environment': {'model': r'iPhone[0-9]+,[0-9]+', 'os': r'[0-9]+(?:\.[0-9]+){0,2}',
                    'build': r'[0-9]{1,3}[A-Z][0-9A-Za-z]{1,12}',
                    'arch': r'arm64e?', 'version': r'0\.(?:1\.0|2\.[01234])',
                    'rootlessLayoutPresent': bool},
    'package': {'id': r'(?:com\.yyyywaiwai\.airquick(?:\.diagnostics)?|dev\.airquick)',
                'version': r'[0-9A-Za-z.+:~_-]{1,64}', 'architecture': r'(?:iphoneos-arm64|iphoneos-arm|all)',
                'present': bool, 'installed': bool},
    'image': {'name': r'(?:AirQuick\.dylib|AirQuickCore)', 'loaded': bool, 'statSucceeded': bool,
              'sha256': r'(?:[0-9a-fA-F]{64}|unavailable)', 'hashSource': r'disk'},
    'framework': {'phase': 'phase', 'name': r'(?:ClassroomKit|ClassKit|Sharing|Network|Combine|UIKitCore)', 'loaded': bool},
    'class': {'name': 'class', 'present': bool, 'owner': 'owner', 'phase': 'phase'},
    'method': {'class': 'class', 'selector': 'selector', 'present': bool,
               'encoding': 'encoding', 'arguments': int, 'owner': 'owner', 'phase': 'phase'},
    'symbol': {'name': 'symbol', 'present': bool, 'owner': 'owner', 'phase': 'phase'},
    'mode': {'type': 'class', 'value': r'(?:Everyone|other|missing)', 'synchronized': bool,
             'elapsedMs': int, 'bridgePresent': bool},
    'ui': {'class': 'class', 'navigationClass': 'class', 'requestSelector': bool,
           'encoding': 'encoding', 'main': bool, 'phase': 'phase'},
    'capability': {'phase': 'phase', 'stage': r'(?:view_lifecycle|subject_symbol|network_symbols|receiver_api|controller_send|legacy_browser)', 'available': bool, 'missing': int},
    'devices': {'count': int},
    'transfer': {'localToken': r't[1-9][0-9]{0,8}', 'progressPermille': int, 'direction': r'(?:incoming|outgoing|other)',
                 'state': r'(?:connecting|waiting|sending|receiving|awaitingConsent|awaiting_consent|awaitingAcceptance|transferring|complete|completed|failed|cancelled|consent|finished|rejected|other)'},
    'heartbeat': {},
    'snapshot_error': {'reason': r'(?:preferences_timeout|preferences_pending|exception|image_read|package_status_unreadable)'},
}
FORMATS = {
    'phase': r'(?:initial|periodic|consent)',
    'class': r'[A-Za-z_][A-Za-z0-9_$\.]{0,191}',
    'owner': r'[A-Za-z_][A-Za-z0-9_.+-]{0,127}',
    'selector': r'[A-Za-z_][A-Za-z0-9_:]{0,191}',
    'encoding': r'[A-Za-z0-9_@#:\[\]{}()\^?*"=.+\-]{1,512}',
    'symbol': r'(?:nw_[A-Za-z0-9_]{1,120}|MSHookFunction|\$s7Combine18PassthroughSubjectC4sendyyxF)',
}
UUID = re.compile(r'[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}')


def clean_diagnostic(obj):
    event = obj.get('event')
    if not isinstance(event, str) or event not in DIAG_FIELDS:
        raise ValueError('invalid event')
    clean = {'event': event}
    for key, kind in {'seq': int, **DIAG_FIELDS[event]}.items():
        value = obj.get(key)
        if kind is int:
            if type(value) is int and 0 <= value <= 2**63 - 1 and (key != 'progressPermille' or value <= 1000):
                clean[key] = value
        elif kind is bool:
            if type(value) is bool or (type(value) is int and value in (0, 1)):
                clean[key] = bool(value)
        elif isinstance(value, str) and not UUID.search(value):
            if re.fullmatch(FORMATS.get(kind, kind), value):
                clean[key] = value
    return clean


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')


def fields(text, allowed):
    return {k: int(v) for k, v in NUMBERS.findall(text) if k in allowed and -(2**63) <= int(v) <= 2**63 - 1}


def parse_line(line, stats):
    match = PREFIX.match(line)
    if not match:
        return None
    process = match.group('process')
    meta = {'timestamp': match.group('timestamp'), 'process': process, 'pid': int(match.group('pid'))}
    message = line[match.end():].strip()
    if message.startswith('AirQuickDiagnostics:'):
        payload = message[len('AirQuickDiagnostics:'):].strip()
        try:
            obj = json.loads(payload)
            if not isinstance(obj, dict):
                raise ValueError('invalid object')
            clean = clean_diagnostic(obj)
        except (ValueError, TypeError):
            stats['parse_errors'] += 1
            return None
        return dict(meta, source='diagnostic', **clean)
    if message.startswith('AQBLE-DIAG:'):
        rest = message[len('AQBLE-DIAG:'):]
        name = rest.split(' ', 1)[0]
        if name in BLE_EVENTS:
            return dict(meta, source='ble', event=name, values=fields(rest, BLE_KEYS))
    if message.startswith('AirQuick:'):
        rest = message[len('AirQuick:'):].strip()
        for name in ('incoming terminal', 'incoming frame error'):
            if rest.startswith(name + ' '):
                values = {}
                for token in rest.split():
                    parts = token.split('=')
                    if len(parts) != 2:
                        continue
                    key, value = parts
                    if key == 'reason' and value in INCOMING_REASONS:
                        values[key] = value
                    if name == 'incoming frame error' and key == 'stage' and value in INCOMING_STAGES:
                        values[key] = value
                return dict(meta, source='airquick', event=name, values=values)
        for start, (name, allowed) in sorted(AIRQUICK.items(), key=lambda entry: -len(entry[0])):
            if rest == start or rest.startswith(start + ' ') or (start.endswith('=') and rest.startswith(start)) or (start == 'modern browser state' and rest.startswith(start + '=')):
                return dict(meta, source='airquick', event=name, values=fields(rest, allowed))
    if process == 'bluetoothd':
        for needle, name in BT_EVENTS.items():
            if needle in message:
                values = {k.lower(): int(v) for k, v in BT_NUMBERS.findall(message)}
                return dict(meta, source='bluetooth', event=name, values=values)
    return None


def write_record(out, record):
    out.write(json.dumps(record, ensure_ascii=True, separators=(',', ':')) + '\n')
    out.flush()


def consume(lines, out, stats):
    for line in lines:
        stats['lines_read'] += 1
        record = parse_line(line, stats)
        if record is not None:
            write_record(out, record)
            stats['events_saved'] += 1
            counts = stats.setdefault('sources', {})
            counts[record['source']] = counts.get(record['source'], 0) + 1


def stream_usb(args, out, stats):
    command = ['idevicesyslog', '--no-colors', '-x', '-p', 'AirDrop|sharingd|bluetoothd|SpringBoard|ReportCrash']
    if args.udid:
        command += ['--udid', args.udid]
    proc = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0)
    selector = selectors.DefaultSelector()
    selector.register(proc.stdout, selectors.EVENT_READ, 'stdout')
    selector.register(proc.stderr, selectors.EVENT_READ, 'stderr')
    buffer = bytearray()
    dropping = False
    started = time.monotonic()
    try:
        while selector.get_map():
            remaining = args.seconds - (time.monotonic() - started)
            if remaining <= 0:
                stats['timed_out'] = True
                break
            for key, _ in selector.select(min(remaining, 0.5)):
                data = os.read(key.fd, 65536)
                if not data:
                    selector.unregister(key.fileobj)
                    continue
                if key.data == 'stderr':
                    stats['stderr_bytes'] += len(data)
                    continue
                for byte in data:
                    if byte == 10:
                        if dropping:
                            stats['parse_errors'] += 1
                            stats['lines_read'] += 1
                        else:
                            consume([buffer.decode('utf-8', 'replace')], out, stats)
                        buffer.clear()
                        dropping = False
                    elif not dropping:
                        buffer.append(byte)
                        if len(buffer) > 65536:
                            buffer.clear()
                            dropping = True
        if buffer and not dropping:
            consume([buffer.decode('utf-8', 'replace')], out, stats)
        elif dropping:
            stats['parse_errors'] += 1
            stats['lines_read'] += 1
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
        proc.wait()
        stats['exit_status'] = proc.returncode
        selector.close()
        proc.stdout.close()
        proc.stderr.close()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', required=True, help='New JSONL file (will not overwrite)')
    parser.add_argument('--input', help='Read an existing syslog file instead of a device')
    parser.add_argument('--udid', help='USB device UDID; never saved to JSONL')
    parser.add_argument('--seconds', type=float, default=180)
    args = parser.parse_args(argv)
    if not 0 < args.seconds <= 86400:
        parser.error('--seconds must be between 0 and 86400')
    if args.input and args.udid:
        parser.error('--input and --udid are mutually exclusive')
    stats = {'lines_read': 0, 'events_saved': 0, 'parse_errors': 0,
             'stderr_bytes': 0, 'exit_status': None, 'timed_out': False,
             'interrupted': False, 'tool_error': False, 'sources': {}}
    try:
        fd = os.open(args.output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except OSError:
        print('出力ファイルを新規作成できません。', file=sys.stderr)
        return 1
    with os.fdopen(fd, 'w', encoding='utf-8') as out:
        write_record(out, {'type': 'header', 'format': 1, 'started': now(),
                           'input': 'file' if args.input else 'usb'})
        try:
            if args.input:
                with open(args.input, encoding='utf-8', errors='replace') as source:
                    consume(source, out, stats)
            else:
                stream_usb(args, out, stats)
                stats['tool_error'] = not stats['timed_out']
        except KeyboardInterrupt:
            stats['interrupted'] = True
        except (OSError, ValueError):
            stats['tool_error'] = True
        finally:
            write_record(out, {'type': 'end', 'finished': now(), **stats})
    return 1 if stats['tool_error'] else 0


if __name__ == '__main__':
    sys.exit(main())
