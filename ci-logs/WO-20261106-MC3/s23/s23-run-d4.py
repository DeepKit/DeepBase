# -*- coding: utf-8 -*-
"""S23 W-3：Debug D4 全量重跑（串行窗口守门 + 真实退出码 + 起止时刻 + 原件哈希）。

形态沿用 S21 的 .tmp/s21/w3-a5-serial.py：cwd = 主树根、TEMP 固化到 .tmp/s23/testtmp、
stdin 保持开管并喂 8 个 LF、--xmlfile + --exitbehavior:Continue。
差异：S23 的串行前置只有「全机无 DeepBaseTests.exe」（工单 §23.1 W-3），
不再等待第三仓三形态；第三仓与 s22-d7 均冻结只读。
"""
import os, subprocess, time, datetime, pathlib, hashlib

ROOT = pathlib.Path(r'D:\_Progs\02Business\DeepBase')
TREE = ROOT / '.tmp' / 's20-r2'
EXE = TREE / '.tmp' / 'build-gate' / 'exe' / 'Tests' / 'DeepBaseTests.exe'
EVID = ROOT / 'ci-logs' / 'WO-20261106-MC3' / 's23'
WIN = EVID / 's23-serial-window.txt'
XML = EVID / 's23-d4-self.xml'
LOG = EVID / 's23-d4-self.log'
META = EVID / 's23-d4-self.meta.txt'
TMP = ROOT / '.tmp' / 's23' / 'testtmp'
TMP.mkdir(parents=True, exist_ok=True)
EVID.mkdir(parents=True, exist_ok=True)


def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def log(s):
    line = '%s %s' % (datetime.datetime.now().astimezone().isoformat(), s)
    with open(WIN, 'a', encoding='utf-8') as f:
        f.write(line + '\n')
    print(line, flush=True)


def d4_running():
    """tasklist 为系统 ANSI 编码，必须 mbcs + errors=replace；/FI 过滤不可省。"""
    try:
        r = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq DeepBaseTests.exe',
                            '/FO', 'CSV', '/NH'], capture_output=True,
                           encoding='mbcs', errors='replace', timeout=30)
        return 'DeepBaseTests.exe' in (r.stdout or '')
    except Exception as e:
        log('TASKLIST_ERROR=%r (fail-closed: 视为仍在跑)' % (e,))
        return True


head = subprocess.check_output(['git', '-C', str(TREE), 'rev-parse', 'HEAD'], text=True).strip()
log('SERIAL_GATE_START')
log('判据面=Debug | 目标总数 5415 | 非绿集合判据=既有 48 例基线')
log('产品树HEAD=%s' % head)
log('EXE=%s bytes=%s sha256=%s' % (EXE, EXE.stat().st_size, sha(EXE)))

deadline = time.time() + 30 * 60
ready = False
last_note = 0.0
while time.time() < deadline:
    if not d4_running():
        ready = True
        break
    if time.time() - last_note > 60:
        last_note = time.time()
        log('WAIT any_d4_process=True')
    time.sleep(10)

if ready:
    log('SERIAL_WINDOW=CLEAN (全机无 DeepBaseTests.exe 进程)')
else:
    log('SERIAL_WINDOW=TIMEOUT_30min FAIL_CLOSED_ABORT')
    raise SystemExit(2)

env = os.environ.copy()
env['TEMP'] = env['TMP'] = env['TMPDIR'] = str(TMP)
env['CODEBUDDY_SAFE_DELETE_ENABLED'] = '0'  # 仅宿主环境记录，不计入交付、不用于盖缺陷

args = [str(EXE), '--xmlfile:' + str(XML), '--exitbehavior:Continue']
t0 = datetime.datetime.now().astimezone()
log('D4_START %s ARGS=%s' % (t0.isoformat(), ' '.join(args[1:])))

rc, note = None, ''
with open(LOG, 'wb') as f:
    p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=f,
                         stderr=subprocess.STDOUT, env=env, cwd=str(ROOT))
    try:
        try:
            p.stdin.write(b'\n' * 8)
            p.stdin.flush()
        except Exception as e:
            note = 'stdin-feed: %r' % (e,)
        rc = p.wait(timeout=2700)
    except subprocess.TimeoutExpired:
        p.kill()
        rc = 'TIMEOUT_2700s'
    finally:
        try:
            p.stdin.close()
        except Exception:
            pass

t1 = datetime.datetime.now().astimezone()
with open(META, 'w', encoding='utf-8') as m:
    m.write('JUDGE_FACE=Debug\n')
    m.write('CRITERION=5415 total; nongreen set == 48-case baseline; classify 9/39/0/0\n')
    m.write('TREE_HEAD=%s\n' % head)
    m.write('EXE=%s\n' % EXE)
    m.write('EXE_BYTES=%d\n' % EXE.stat().st_size)
    m.write('EXE_SHA256=%s\n' % sha(EXE))
    m.write('ARGS=%s\n' % ' '.join(args[1:]))
    m.write('TEMP=%s\n' % TMP)
    m.write('START=%s\n' % t0.isoformat())
    m.write('END=%s\n' % t1.isoformat())
    m.write('DURATION_S=%.1f\n' % (t1 - t0).total_seconds())
    m.write('REAL_EXIT=%s\n' % rc)
    m.write('XML=%s bytes=%s sha256=%s\n' % (XML, XML.stat().st_size if XML.exists() else 'MISSING',
                                             sha(XML) if XML.exists() else 'MISSING'))
    m.write('LOG=%s bytes=%s\n' % (LOG, LOG.stat().st_size if LOG.exists() else 'MISSING'))
    m.write('STDIN_NOTE=%s\n' % (note or 'open-pipe, 8 LF fed, writer held open until wait returned'))
log('D4_END REAL_EXIT=%s DURATION_S=%.1f XML_BYTES=%s' %
    (rc, (t1 - t0).total_seconds(), XML.stat().st_size if XML.exists() else 'MISSING'))
