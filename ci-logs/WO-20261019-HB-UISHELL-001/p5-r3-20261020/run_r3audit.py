"""Replay harness for the P5-R3 delivery audit fixture (WO-20261019-HB-UISHELL-001 §16).

Runs every UIShell.R3Audit mode, archives the raw console log, the real process exit
code and the run data directory next to it, and summarises the result in JSON.

A focus-mode attempt that dies before producing any observation (the interactive
desktop is not always available on this machine) is retried within a bounded number of
attempts and every attempt is archived; an assertion failure is never retried away.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
EXE = os.path.join(HERE, 'build', 'bin', 'UIShell.R3Audit.exe')
RUN_DIR = os.path.join(HERE, 'run')
MODES = ['editor', 'focus', 'provider', 'command', 'state', 'pagehost', 'dualproc']
# Focus is the only mode that presents a real window. On this machine the interactive
# desktop alternates between the console and the RDP session; while the session is not
# presenting, TForm.Show dies inside the OS activation path (0xC0000005) before any
# assertion runs. A minimal standalone probe that shows the same product control crashes
# at the same rate, so the attempts below absorb the desktop window, never a red assertion.
FOCUS_ATTEMPTS = 6
ATTEMPT_GAP_S = 2
BASEDIR_RE = re.compile(r'^BASEDIR=(.*)$', re.MULTILINE)
TOTAL_RE = re.compile(r'^TOTAL=(\d+) FAIL=(\d+)', re.MULTILINE)


def run_once(args, log_path):
    proc = subprocess.run([EXE] + args, cwd=os.path.dirname(EXE),
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    text = proc.stdout.decode('utf-8', errors='replace')
    with open(log_path, 'w', encoding='utf-8', newline='\n') as handle:
        handle.write(text)
    total = TOTAL_RE.search(text)
    basedir = BASEDIR_RE.search(text)
    return {
        'exit': proc.returncode,
        'log': os.path.relpath(log_path, HERE),
        'total': int(total.group(1)) if total else None,
        'failed': int(total.group(2)) if total else None,
        'basedir': basedir.group(1).strip() if basedir else None,
    }


def archive_data(basedir, dest):
    if not basedir or not os.path.isdir(basedir):
        return None
    if os.path.isdir(dest):
        shutil.rmtree(dest)
    shutil.move(basedir, dest)
    return os.path.relpath(dest, HERE)


def main():
    os.makedirs(RUN_DIR, exist_ok=True)
    summary = {}
    for mode in MODES:
        attempts = []
        budget = FOCUS_ATTEMPTS if mode == 'focus' else 1
        for index in range(1, budget + 1):
            suffix = '' if budget == 1 else '-attempt%d' % index
            result = run_once([mode], os.path.join(RUN_DIR, 'r3audit-%s%s.log' % (mode, suffix)))
            attempts.append(result)
            if result['total'] is not None:
                break
            time.sleep(ATTEMPT_GAP_S)
        chosen = attempts[-1]
        data_dir = archive_data(chosen['basedir'],
                                os.path.join(RUN_DIR, 'r3audit-%s-data' % mode))
        summary[mode] = {
            'exit': chosen['exit'],
            'total': chosen['total'],
            'failed': chosen['failed'],
            'log': chosen['log'],
            'data': data_dir,
            'attempts': len(attempts),
            'attempt_exits': [item['exit'] for item in attempts],
            'desktop_unavailable_attempts': sum(1 for item in attempts if item['total'] is None),
        }
        print(mode, summary[mode], file=sys.stderr)

    ok = all(item['failed'] == 0 and item['exit'] == 0 and item['total']
             for item in summary.values())
    summary['overall'] = 'PASS' if ok else 'FAIL'
    with open(os.path.join(RUN_DIR, 'r3audit-summary.json'), 'w', encoding='utf-8', newline='\n') as handle:
        json.dump(summary, handle, indent=2, ensure_ascii=False)
        handle.write('\n')
    return 0 if ok else 1


if __name__ == '__main__':
    sys.exit(main())
