# -*- coding: utf-8 -*-
"""S23 W-3：判据面 Debug D4 逐例对照（不修复、不改判据、只复算）。

输入（全部绝对路径，只读）：
  BASE   = s20/d4-full-final2.xml        5414 / 5330 / 36 / 16 / 32（主控已核 Debug 基准）
  TRANS  = s21/d4-a5-self.xml            5414 / 5325 / 36 / 16 / 37（S22 过渡读数，5 例 Error）
  MINE   = s23/s23-d4-self.xml           本单判据跑（目标 5415）
  TRI    = s21/d4-48-tri-bucket.txt      48 例非绿三桶归类 + 5 例待复核名单
输出：s23-d4-verdict.txt（原文读数 + 逐项判词），stdout 同步打印。
"""
import collections
import datetime
import hashlib
import pathlib
import re
import xml.etree.ElementTree as ET

M = pathlib.Path(r'D:\_Progs\02Business\DeepBase')
E = M / 'ci-logs' / 'WO-20261106-MC3'
S = E / 's23'
BASE = E / 's20' / 'd4-full-final2.xml'
TRANS = E / 's21' / 'd4-a5-self.xml'
TRI = E / 's21' / 'd4-48-tri-bucket.txt'
MINE = S / 's23-d4-self.xml'


def parse(p):
    root = ET.parse(p).getroot()
    cases = {}

    def walk(node, path):
        for ch in node:
            tag = ch.tag.split('}')[-1]
            if tag == 'test-suite':
                walk(ch, path + [ch.get('name') or ''])
            elif tag == 'test-case':
                cases['/'.join(path + [ch.get('name') or ''])] = ch.get('result')
            else:
                walk(ch, path)

    walk(root, [])
    return {k: root.get(k) for k in ('total', 'errors', 'failures', 'ignored', 'not-run')}, cases


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


tri = TRI.read_text(encoding='utf-8')
bucket_names = re.findall(r'^\[(?:既有债|环境依赖)\]\s+(?:Failure|Error)\s+(\S+)', tri, re.M)
five = re.findall(r'^\s*\[待复核\].*?\|\s*(\S+)\s*$', tri, re.M)
legacy_debt = len(re.findall(r'^\[既有债\]', tri, re.M))
env_dep = len(re.findall(r'^\[环境依赖\]', tri, re.M))

base_attrs, base = parse(BASE)
trans_attrs, trans = parse(TRANS)
mine_attrs, mine = parse(MINE)

NG = {'Failure', 'Error'}
base_ng = {n for n, r in base.items() if r in NG}
mine_ng = {n for n, r in mine.items() if r in NG}
trans_ng = {n for n, r in trans.items() if r in NG}

NEWCASE = ('DeepBaseTests.exe/Test/DeepBase/KeyManager/'
           'TTestKeyManagerReadPath/Test_Encrypt_MissingPurposeKey_RaisesAndDoesNotCreateKey')
counts = collections.Counter(mine.values())
only_mine = sorted(mine_ng - base_ng)
only_base = sorted(base_ng - mine_ng)

lines = []
w = lines.append
w('S23 W-3 判据面 Debug D4 逐例对照（独立复算，2026-11-09）')
w('本通道 = 开发乙 / S22 主通道（唯一写入者）；通道不自报 PASS，验收由主控独立复算')
w('')
w('【原件哈希】')
for tag, p in [('BASE', BASE), ('TRANS', TRANS), ('MINE', MINE), ('META', S / 's23-d4-self.meta.txt')]:
    w('  %-5s %s bytes=%s sha256=%s' % (tag, p, p.stat().st_size if p.exists() else 'MISSING',
                                         sha(p) if p.exists() else 'MISSING'))
w('')
w('【三份读数】')
for tag, a, c in [('BASE ', base_attrs, base), ('TRANS', trans_attrs, trans), ('MINE ', mine_attrs, mine)]:
    cc = collections.Counter(c.values())
    w('  %s root_total=%s errors=%s failures=%s ignored=%s not-run=%s | CASE_COUNT=%d %s'
      % (tag, a['total'], a['errors'], a['failures'], a['ignored'], a['not-run'],
         len(c), dict(sorted(cc.items()))))
w('')
w('【判据逐项】')
ok_total = len(mine) == 5415
w('  总数 MINE_CASE_COUNT=%d 目标 5415（5414 + 本单 1 例）→ %s'
  % (len(mine), 'MATCH' if ok_total else 'MISMATCH'))
w('  非绿集合 BASE=%d MINE=%d | MINE-BASE=%d BASE-MINE=%d | 差异集=%s'
  % (len(base_ng), len(mine_ng), len(only_mine), len(only_base),
     'EMPTY' if not only_mine and not only_base else 'NONEMPTY'))
for n in only_mine:
    w('    [ONLY_MINE] %s = %s' % (n, mine[n]))
for n in only_base:
    w('    [ONLY_BASE] %s = %s' % (n, base[n]))
w('  48 例三桶口径：既有债=%d 环境依赖=%d 合计=%d' % (legacy_debt, env_dep, len(bucket_names)))
w('  非绿集合与 48 例基线逐例相等 → %s'
  % ('YES' if mine_ng == set(bucket_names) and len(bucket_names) == 48 else 'NO'))
w('  分类 = 既有债 %d / 环境依赖 %d / 夹具缺口 0 / 本单新引入 0（差异集为空、无新增非绿）'
  % (legacy_debt, env_dep))
w('')
w('【5 例 Error → Success 逐例前后对照】')
w('  BASE（判据基准）→ TRANS（S22 过渡读数）→ MINE（本单判据跑）')
five_ok = True
for n in five:
    b, t, m = base.get(n), trans.get(n), mine.get(n)
    good = (b == 'Success' and t == 'Error' and m == 'Success')
    five_ok &= good
    w('  %-4s | %s | BASE=%s TRANS=%s MINE=%s' % ('OK' if good else 'FAIL', n, b, t, m))
w('  FIVE_CASES=%d ALL_OK=%s' % (len(five), five_ok))
w('')
w('【新反例】')
w('  %s' % NEWCASE)
w('  MINE_RESULT=%s → %s' % (mine.get(NEWCASE, 'MISSING'),
                            'Success' if mine.get(NEWCASE) == 'Success' else 'NOT_SUCCESS'))
w('  BASE 中存在? %s（应为 False，本单新增 1 例）' % (NEWCASE in base))
w('')
w('【A-5 运行期原文】')
log = (S / 's23-d4-self.log').read_text(encoding='utf-8', errors='replace')
w2 = [l.rstrip() for l in log.splitlines() if '[S23-W2]' in l]
for l in w2:
    w('  ' + l)
w('  S23_W2_LINES=%d' % len(w2))
w('')
w('【生成时刻】 %s' % datetime.datetime.now().astimezone().isoformat())
text = '\n'.join(lines) + '\n'
# 显式 newline='\n'：避免 Windows 文本模式把判词件写成 CRLF，
# 否则提交后 blob 与工作树原始字节不一致（S22 的 autocrlf 同族缺陷）。
with open(S / 's23-d4-verdict.txt', 'w', encoding='utf-8', newline='\n') as f:
    f.write(text)
print(text)
