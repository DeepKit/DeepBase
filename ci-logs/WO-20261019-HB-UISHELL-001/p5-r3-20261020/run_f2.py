"""P5-R3-F2 regression and gate harness for WO-20261019-HB-UISHELL-001 (开发乙).

Every entry runs one command, archives its raw stdout/stderr, records the real exit code,
the wall time and the sha256 of the log. No entry infers success from a self-reported line,
and the external UIA chain keeps the client and the server exits separate.
"""

import datetime
import glob
import hashlib
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
DCC = r'D:/Program Files (x86)/Embarcadero/Studio/37.0/bin/dcc64.exe'
BIN = os.path.join(HERE, 'build', 'bin')
LOGS = os.path.join(HERE, 'f2')
RUNTIME = os.path.join(LOGS, 'runtime')

UNITS = ';'.join([os.path.join(REPO, 'Core'), os.path.join(REPO, 'VCL'),
                  os.path.join(REPO, 'Persistence'), os.path.join(REPO, 'Tools', 'UIShellGallery'),
                  os.path.join(REPO, 'Tests', 'Probes', 'HB-UIShellProbe')])

TARGETS = [
    ('probe', os.path.join(REPO, 'Tests', 'Probes', 'HB-UIShellProbe', 'HB.UIShellProbe.dpr')),
    ('r3audit', os.path.join(REPO, 'Tests', 'Probes', 'HB-UIShellProbe', 'UIShell.R3Audit.dpr')),
    ('p1audit', os.path.join(REPO, 'Tests', 'Probes', 'HB-UIShellProbe', 'UIShell.P1Audit.dpr')),
    ('r1boundary', os.path.join(REPO, 'Tests', 'Probes', 'HB-UIShellProbe',
                                'UIShell.R1BoundaryAudit.dpr')),
    ('r2audit', os.path.join(HERE, 'build', 'UIShell.R2Audit.dpr')),
    ('external-server3', os.path.join(HERE, 'build', 'UIShell.ExternalUIAServer3.dpr')),
]

GATES = [
    ('gate-encoding', ['node', os.path.join(REPO, '09_工程脚本', 'encoding-gate',
                                            'check_pas_encoding.js')]),
    ('gate-encoding-vcl', ['node', os.path.join(REPO, '09_工程脚本', 'encoding-gate',
                                                 'check_pas_encoding.js'),
                           '--root', os.path.join(REPO, 'VCL')]),
    ('gate-encoding-persistence', ['node', os.path.join(REPO, '09_工程脚本', 'encoding-gate',
                                                         'check_pas_encoding.js'),
                                   '--root', os.path.join(REPO, 'Persistence')]),
    ('gate-mojibake', ['node', os.path.join(REPO, '09_工程脚本', 'mojibake-gate',
                                            'check_mojibake.js')]),
    ('gate-eol', ['node', os.path.join(REPO, '09_工程脚本', 'eol-gate', 'check_eol.js'),
                  '--root', '.']),
    ('gate-contrast', ['node', os.path.join(REPO, '09_工程脚本', 'contrast-gate',
                                            'check_palette_contrast.js')]),
    ('gate-managed-copy', ['node', os.path.join(REPO, '09_工程脚本', 'managed-copy-gate',
                                                 'check_managed_copy.js')]),
    ('gate-build-ownership', ['node', os.path.join(REPO, '09_工程脚本', 'build-ownership',
                                                    'check_build_ownership.js')]),
]

R3AUDIT_MODES = ['editor', 'focus', 'provider', 'command', 'state', 'pagehost', 'dualproc']
R2AUDIT_MODES = ['uiaedit', 'theme', 'selection', 'cachev2']


def utcnow():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def sha256(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b''):
            digest.update(chunk)
    return digest.hexdigest()


def read_total(log_path):
    text = open(log_path, encoding='utf-8', errors='replace').read()
    counts = None
    for line in text.splitlines():
        if line.startswith('TOTAL='):
            parts = dict(item.split('=') for item in line.split() if '=' in item)
            try:
                counts = (int(parts['TOTAL']), int(parts['FAIL']))
            except (KeyError, ValueError):
                return None
    return counts


def execute(label, argv, log_name, timeout_s, cwd=REPO):
    os.makedirs(LOGS, exist_ok=True)
    log_path = os.path.join(LOGS, log_name)
    started = time.time()
    record = {'label': label, 'command': argv, 'cwd': cwd, 'started_utc': utcnow()}
    timed_out = False
    try:
        proc = subprocess.run(argv, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              timeout=timeout_s)
        code = proc.returncode
        text = proc.stdout
    except subprocess.TimeoutExpired as exc:
        timed_out = True
        code = -1
        text = (exc.stdout or b'') + b'\n[ harness timeout ]\n'
    record['ended_utc'] = utcnow()
    record['wall_seconds'] = round(time.time() - started, 2)
    record['exit_code'] = code
    record['timed_out'] = timed_out
    with open(log_path, 'wb') as handle:
        handle.write(text)
    record['log'] = os.path.relpath(log_path, HERE).replace('\\', '/')
    record['log_sha256'] = sha256(log_path)
    counts = read_total(log_path)
    if counts:
        record['assertions_total'], record['assertions_failed'] = counts
    print('%-28s exit=%-6s %ss %s' % (label, code, record['wall_seconds'],
                                      counts or ''), file=sys.stderr)
    return record


def external_chain():
    """Client and server are recorded separately; a client 0 must never absorb a server crash."""
    work_dir = os.path.join(RUNTIME, 'external-' + str(int(time.time())))
    os.makedirs(work_dir, exist_ok=True)
    server_log = os.path.join(LOGS, 'f2-external-server3.log')
    client_log = os.path.join(LOGS, 'f2-external-client.log')
    os.makedirs(LOGS, exist_ok=True)
    started = utcnow()
    with open(server_log, 'wb') as handle:
        proc = subprocess.Popen([os.path.join(BIN, 'UIShell.ExternalUIAServer3.exe'), work_dir],
                                cwd=BIN, stdout=handle, stderr=subprocess.STDOUT)
        handle_file = os.path.join(work_dir, 'uia-grid-hwnd.txt')
        deadline = time.time() + 20
        while not os.path.exists(handle_file) and time.time() < deadline:
            time.sleep(0.05)
        found = os.path.exists(handle_file)
        client = execute('external-uia-client',
                         ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass',
                          '-File', os.path.join(HERE, 'build', 'External.UIAClient.ps1'),
                          '-HandleFile', handle_file],
                         'f2-external-client.log', 90)
        with open(os.path.join(work_dir, 'uia-stop.txt'), 'w') as stop:
            stop.write('stop\n')
        try:
            server_code = proc.wait(timeout=30)
        except subprocess.TimeoutExpired:
            proc.kill()
            server_code = proc.wait()
    with open(server_log, 'a', encoding='utf-8') as handle:
        handle.write('\n[ harness ] server handle file present=%s\n' % found)
    server = {
        'label': 'external-uia-server3',
        'command': [os.path.join(BIN, 'UIShell.ExternalUIAServer3.exe'), work_dir],
        'started_utc': started, 'ended_utc': utcnow(),
        'exit_code': server_code, 'timed_out': False,
        'log': os.path.relpath(server_log, HERE).replace('\\', '/'),
        'log_sha256': sha256(server_log),
        'client_log_sha256': client.get('log_sha256'),
    }
    print('%-28s exit=%-6s' % ('external-uia-server3', server_code), file=sys.stderr)
    return [client, server]


def main():
    os.makedirs(RUNTIME, exist_ok=True)
    records = []

    for name, source in TARGETS:
        dcu = os.path.join(HERE, 'build', 'dcu-' + name)
        os.makedirs(dcu, exist_ok=True)
        argv = [DCC, '-B', '-Q', '-U' + UNITS, '-N0' + dcu, '-E' + BIN, source]
        records.append(execute('build-' + name, argv, 'f2-build-%s.log' % name, 300))

    for label, argv in GATES:
        records.append(execute(label, argv, 'f2-%s.log' % label, 300))

    records.append(execute('gate-build-all',
                           ['node', os.path.join(REPO, '09_工程脚本', 'build-gate',
                                                 'check_build.js'), '--all'],
                           'f2-gate-build-all.log', 900))

    for mode in R3AUDIT_MODES:
        # Focus is the only mode that presents a real window. On this machine the interactive
        # desktop alternates between the console and the RDP session; while the session is not
        # presenting, TForm.Show dies inside the OS activation path (0xC0000005) before any
        # assertion runs, and a minimal standalone probe that shows the same product control
        # crashes at the same rate. Only a crash with zero observations is retried; a red
        # assertion is never retried away, and every attempt keeps its own log and exit code.
        attempts = 6 if mode == 'focus' else 1
        for index in range(attempts):
            suffix = '' if attempts == 1 else '-attempt%d' % (index + 1)
            record = execute('run-r3audit-%s%s' % (mode, suffix),
                             [os.path.join(BIN, 'UIShell.R3Audit.exe'), mode],
                             'f2-run-r3audit-%s%s.log' % (mode, suffix), 180)
            records.append(record)
            if record.get('assertions_total') is not None:
                break
            time.sleep(2)

    for mode in R2AUDIT_MODES:
        records.append(execute('run-r2audit-' + mode,
                               [os.path.join(BIN, 'UIShell.R2Audit.exe'), mode],
                               'f2-run-r2audit-%s.log' % mode, 180))

    records.append(execute('run-p1audit', [os.path.join(BIN, 'UIShell.P1Audit.exe')],
                           'f2-run-p1audit.log', 180))
    records.append(execute('run-r1boundary', [os.path.join(BIN, 'UIShell.R1BoundaryAudit.exe')],
                           'f2-run-r1boundary.log', 180))

    records.extend(external_chain())

    for path in sorted(glob.glob(os.path.join(BIN, '*.exe'))):
        records.append({'artifact': os.path.relpath(path, HERE).replace('\\', '/'),
                        'sha256': sha256(path), 'bytes': os.path.getsize(path)})

    out = os.path.join(LOGS, 'f2-summary.json')
    with open(out, 'w', encoding='utf-8') as handle:
        json.dump(records, handle, indent=2)
        handle.write('\n')
    print('summary -> %s' % out, file=sys.stderr)


if __name__ == '__main__':
    main()
