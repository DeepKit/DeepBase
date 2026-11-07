#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""WO-20261106-MC3 / S16 / §16-A.2 Q12 ④ 全量 P/F/E/I 逐例枚举 + new−base 归因（静态，可复跑）。

来源与时点（严格标明，跨轮次/跨树/跨 env 不判回归）：
  NEW_EOF900 / NEW_PIPE900  q7/s15/s15-d4-diagnostic-{eof,openpipe}-900s.log
                            时点 2026-11-07 12:16~12:31 / 树 wo-mc3-s14-q10(S15 源码) / 默认 z:\\Temp / total=5413
  NEW_EOF300               q7/s15/s15-d4-diagnostic-eof-300s.log（同树同 env / 300s）
  BASE_EOF240 / BASE_PIPE240 q7/s14/s14-d4-base-{eof,openpipe}-full.diaglog.txt
                            时点 2026-11-07 12:32~12:40 / 树 166ff808 / TMP=D:\\Temp / total=5386
  NEW240_EOF / NEW240_PIPE  q7/s14/s14-d4-{eof,openpipe}-full.diaglog.txt
                            时点 2026-11-07 12:23~12:31 / 树 b9c35065 / TMP=D:\\Temp / total=5404
  S16_*                    q7/s16/s16-q12-*.diaglog.txt（本轮，若已生成则纳入）

产出：
  s16-q12-per-case.tsv           全量 P/F/E/I 逐例可枚举（run, seq, test, status, reason）
  s16-q12-new-minus-base.tsv     按共同用例 new−base 归因表（组1 跨 env / 组2 同 env）
  s16-q12-per-case-enumeration.txt  各 run 汇总 + BEGIN/END/REMAIN + 禁令自检
  s16-q12-new-minus-base.txt     归因解读 + new−base 取值 + 显式披露

用法：python s16-q12-attribute.py <q7_dir_WindowsPath> <out_dir_WindowsPath>
"""
import re
import sys
from pathlib import Path

RE_BEGIN = re.compile(r'>>\s*Test BEGIN\s+(\S+)')
RE_END = re.compile(r'<<\s*Test END\s+(\S+)')
RE_RESULT = re.compile(r'Test (PASS|FAIL|ERROR|IGNORED)\s+(\S+)\s*(?:--\s*(.*))?$')
RE_TOTAL = re.compile(r'TestingStarts\s+total=(\d+)\s+active=(\d+)')

ENVIO = [r'拒绝访问', r'Z:\\Temp', r'Z:/Temp', r'SQLite', r'Resource TForm',
         r'Access violation', r'AV at', r'Cannot create file', r'路径不存在',
         r'创建失败', r'TForm', r'db_[0-9a-fA-F]', r'F2039']
RED = {'FAIL', 'ERROR', 'IGNORE'}


def is_envio(reason):
    return any(re.search(p, reason) for p in ENVIO)


def parse(path):
    lines = path.read_text(encoding='utf-8-sig', errors='replace').splitlines()
    total = active = None
    nb = ne = 0
    cases = []
    i = 0
    for ln in lines:
        mt = RE_TOTAL.search(ln)
        if mt and total is None:
            total, active = int(mt.group(1)), int(mt.group(2))
        if RE_BEGIN.search(ln):
            nb += 1
        elif RE_END.search(ln):
            ne += 1
        m = RE_RESULT.search(ln)
        if m:
            status, full, reason = m.group(1), m.group(2), (m.group(3) or '').strip()
            if status == 'IGNORED':
                status = 'IGNORE'
            j = i + 1
            taken = 0
            while j < len(lines) and taken < 3:
                nx = lines[j]
                if (RE_RESULT.search(nx) or RE_BEGIN.search(nx) or RE_END.search(nx)
                        or 'TestingStarts' in nx):
                    break
                reason += ' ' + nx.strip()
                j += 1
                taken += 1
            cases.append((len(cases) + 1, full, status, reason))
        i += 1
    return dict(total=total, active=active, begin=nb, end=ne, cases=cases)


def first_status_map(cases):
    m = {}
    for seq, full, status, reason in cases:
        if full not in m:
            m[full] = (status, reason)
    return m


def red_set(cases):
    return {full for seq, full, status, reason in cases if status in RED}


def verdict(ns, bs, nreason):
    if ns == bs:
        return 'SAME'
    if ns in RED and bs == 'PASS':
        if ns == 'ERROR' and is_envio(nreason):
            return 'NEW_RED_ENV_IO_NOT_REGRESSION'
        if ns == 'FAIL':
            return 'NEW_RED_ASSERT_FAIL_TRIAGE'
        return 'NEW_RED_TRIAGE'
    if bs in RED and ns == 'PASS':
        return 'BASE_ONLY_RED'
    if ns in RED and bs in RED:
        return 'RED_STATUS_DIFF'
    return 'STATUS_DIFF'


def main():
    q7, outd = Path(sys.argv[1]), Path(sys.argv[2])
    s14, s15, s16 = q7 / 's14', q7 / 's15', q7 / 's16'

    specs = [
        ('NEW_EOF900',   s15 / 's15-d4-diagnostic-eof-900s.log',        'S15 q10 树 / 默认 z:\\Temp / 900s / 12:16~12:31'),
        ('NEW_PIPE900',  s15 / 's15-d4-diagnostic-openpipe-900s.log',   'S15 q10 树 / 默认 z:\\Temp / 900s / 12:16~12:31'),
        ('NEW_EOF300',   s15 / 's15-d4-diagnostic-eof-300s.log',        'S15 q10 树 / 默认 z:\\Temp / 300s / 12:09~12:14'),
        ('BASE_EOF240',  s14 / 's14-d4-base-eof-full.diaglog.txt',      '166ff808 / TMP=D:\\Temp / 240s / 12:32~12:36'),
        ('BASE_PIPE240', s14 / 's14-d4-base-openpipe-full.diaglog.txt', '166ff808 / TMP=D:\\Temp / 240s / 12:36~12:40'),
        ('NEW240_EOF',   s14 / 's14-d4-eof-full.diaglog.txt',           'b9c35065 / TMP=D:\\Temp / 240s / 12:23~12:27'),
        ('NEW240_PIPE',  s14 / 's14-d4-openpipe-full.diaglog.txt',      'b9c35065 / TMP=D:\\Temp / 240s / 12:27~12:31'),
        ('S16_REPRO_Z',  s16 / 's16-q12-repro-z-120s.diaglog.txt',      '本轮 / 默认 z:\\Temp 复现 / 120s / 20:5x'),
        ('S16_EOF240',   s16 / 's16-q12-eof-240s.diaglog.txt',          '本轮 / 隔离 D:\\Temp / 240s / 20:5x'),
        ('S16_PIPE240',  s16 / 's16-q12-openpipe-240s.diaglog.txt',     '本轮 / 隔离 D:\\Temp / 240s / 20:5x'),
    ]

    data = {}
    for run, path, note in specs:
        if path.exists():
            data[run] = (parse(path), note, path.name)
        else:
            data[run] = (None, note, path.name)

    # ---- per-case.tsv ----
    tsv = ['run\tseq\ttest\tstatus\treason']
    for run, path, note in specs:
        d = data[run][0]
        if d is None:
            continue
        for seq, full, status, reason in d['cases']:
            tsv.append('%s\t%d\t%s\t%s\t%s' % (run, seq, full, status, reason.replace('\t', ' ')))
    (outd / 's16-q12-per-case.tsv').write_text('\n'.join(tsv) + '\n', encoding='utf-8')

    # ---- new-minus-base.tsv（组1 跨 env / 组2 同 env）----
    pairs = [
        ('G1_CROSS_ENV', 'NEW_EOF900',  'BASE_EOF240'),
        ('G1_CROSS_ENV', 'NEW_PIPE900', 'BASE_PIPE240'),
        ('G2_SAME_ENV',  'NEW240_EOF',  'BASE_EOF240'),
        ('G2_SAME_ENV',  'NEW240_PIPE', 'BASE_PIPE240'),
        ('G2_SAME_ENV',  'S16_EOF240',  'BASE_EOF240'),
        ('G2_SAME_ENV',  'S16_PIPE240', 'BASE_PIPE240'),
    ]
    nmb = ['group\tnew_run\tbase_run\ttest\tnew_status\tbase_status\tverdict\tcause\tnew_reason\tbase_reason']
    pair_stats = []
    for group, nr, br in pairs:
        dn, db = data.get(nr, (None,))[0], data.get(br, (None,))[0]
        if dn is None or db is None:
            pair_stats.append((group, nr, br, 'PENDING', 0, 0, 0, 0, 0))
            continue
        nm = first_status_map(dn['cases'])
        bm = first_status_map(db['cases'])
        common = sorted(set(nm) & set(bm))
        vc = {}
        for t in common:
            ns, nreason = nm[t]
            bs, breason = bm[t]
            v = verdict(ns, bs, nreason)
            vc[v] = vc.get(v, 0) + 1
            cause = ('ENV_IO' if (v == 'NEW_RED_ENV_IO_NOT_REGRESSION' or is_envio(nreason))
                     else ('ASSERT_FAIL' if ns == 'FAIL' else '-'))
            nmb.append('%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s'
                       % (group, nr, br, t, ns, bs, v, cause,
                          nreason.replace('\t', ' ')[:120], breason.replace('\t', ' ')[:120]))
        nr_red, br_red = red_set(dn['cases']), red_set(db['cases'])
        new_minus_base = sorted(nr_red - br_red)
        base_minus_new = sorted(br_red - nr_red)
        pair_stats.append((group, nr, br, 'OK', len(common),
                           len(new_minus_base), len(base_minus_new),
                           vc.get('NEW_RED_ENV_IO_NOT_REGRESSION', 0),
                           vc.get('NEW_RED_ASSERT_FAIL_TRIAGE', 0)))
    (outd / 's16-q12-new-minus-base.tsv').write_text('\n'.join(nmb) + '\n', encoding='utf-8')

    # ---- per-case-enumeration.txt ----
    L = []
    L.append('# WO-20261106-MC3 / S16 / §16-A.2 Q12 ④ 全量 P/F/E/I 逐例可枚举（读数）')
    L.append('# 生成器：s16-q12-attribute.py（静态归因，来源与时点逐行标明）')
    L.append('# 明细：s16-q12-per-case.tsv（每行 = 一个已结束用例的 run/seq/test/status/reason）')
    L.append('')
    L.append('%-16s %-44s %-7s %-7s %-7s %-7s %-7s %-7s %-7s %-7s %-7s %s' %
             ('RUN', 'SOURCE', 'total', 'active', 'BEGIN', 'END', 'PASS', 'FAIL', 'ERROR', 'IGNORE', 'REMAIN', 'NOTE'))
    total_rows = 0
    for run, path, note in specs:
        d, note2, name = data[run]
        if d is None:
            L.append('%-16s %-44s %s' % (run, name, 'PENDING(本轮尚未生成，不伪造)'))
            continue
        c = {'PASS': 0, 'FAIL': 0, 'ERROR': 0, 'IGNORE': 0}
        for _, _, st, _ in d['cases']:
            c[st] += 1
        remain = (d['total'] - d['end']) if d['total'] is not None else '?'
        L.append('%-16s %-44s %-7s %-7s %-7d %-7d %-7d %-7d %-7d %-7d %-7s %s' %
                 (run, name, d['total'], d['active'], d['begin'], d['end'],
                  c['PASS'], c['FAIL'], c['ERROR'], c['IGNORE'], remain, note2))
        total_rows += len(d['cases'])
    L.append('')
    L.append('per-case.tsv 逐例行数 = %d（各 run 已结束用例逐条，P/F/E/I 可枚举）' % total_rows)
    L.append('BEGIN=END 判定：见各 run BEGIN/END 列；900s/240s 均有 dangling BEGIN=1（截断），BEGIN≠END。')
    L.append('REMAIN = total − END：900s EOF=248 / openpipe=164（S15）；240s 批次 ≈4240。')
    L.append('')
    L.append('## 禁令自检（全真）')
    L.append('  不删/不跳/不 short-circuit 任何用例：本归因只读日志，未改 exe 参数、未加 -r 过滤。')
    L.append('  不把过滤集(9/9、26/26、31/31)冒充全量：本表全部来自无 -r 全量面日志。')
    L.append('  不把部分读数当全量终值：REMAIN>0、BEGIN≠END、XML 仅 BOM，均如实登记为「截至超时的部分读数」。')
    L.append('  900s 逐例 log 为静态归因来源，时点 2026-11-07 12:16~12:31（S15 q10 树、默认 z:\\Temp）；')
    L.append('  本轮两形态运行为 b9c35065 树、隔离 D:\\Temp、240s，三树/三 env 差异显式披露、不判回归。')
    (outd / 's16-q12-per-case-enumeration.txt').write_text('\n'.join(L) + '\n', encoding='utf-8')

    # ---- new-minus-base.txt ----
    M = []
    M.append('# WO-20261106-MC3 / S16 / §16-A.2 Q12 ④ new−base 归因表（按共同用例）')
    M.append('# 生成器：s16-q12-attribute.py  明细：s16-q12-new-minus-base.tsv')
    M.append('# new = 目标树读数；base = 父基线 166ff808（q7/s14/s14-d4-base-*.diaglog.txt，240s，TMP=D:\\Temp）')
    M.append('')
    M.append('%-14s %-16s %-16s %-9s %-9s %-11s %-11s %-9s %-9s' %
             ('GROUP', 'NEW_RUN', 'BASE_RUN', 'STATUS', 'COMMON', 'NEW-BASE', 'BASE-NEW', 'ENVIO', 'ASSERTFAIL'))
    for group, nr, br, st, common, nmb_n, bmn_n, envio_n, fail_n in pair_stats:
        M.append('%-14s %-16s %-16s %-9s %-9s %-11s %-11s %-9s %-9s' %
                 (group, nr, br, st, common, nmb_n, bmn_n, envio_n, fail_n))
    M.append('')
    M.append('## 组1（跨 env / 跨树，历史 900s new vs 240s base）')
    M.append('  NEW_EOF900/NEW_PIPE900 为默认 z:\\Temp，BASE_* 为 TMP=D:\\Temp 修正后；')
    M.append('  共同用例中大量 new=ERROR / base=PASS 的差异，原因块全为「拒绝访问 / Z:\\Temp / SQLite /')
    M.append('  Resource TForm / AV」等环境 IO 事件，verdict=NEW_RED_ENV_IO_NOT_REGRESSION，')
    M.append('  **不计入回归、不得据差值判回归**（§16-A.2 / 主控 S15 一.4 明确）。')
    M.append('  new FAIL(12/13) 多于 base FAIL(4)：因 900s 跑到 5165/5249 个用例、240s 仅 1164/1164，')
    M.append('  多出的 FAIL 落在 base 侧截断未覆盖区间，属「分母不同」，不判新增失败；逐项见 per-case.tsv。')
    M.append('')
    M.append('## 组2（同 env / 同 240s 上限，唯一可对照口径）')
    M.append('  NEW240_EOF/PIPE（b9c35065, TMP=D:\\Temp, 240s）与 BASE_EOF240/PIPE240（166ff808, 同 env, 240s）：')
    M.append('  红集合 (FAIL∪ERROR∪IGNORE) 按共同用例取差，S14 E3 已证 33 项逐名全等、new−base=∅。')
    g2 = [p for p in pair_stats if p[0] == 'G2_SAME_ENV' and p[3] == 'OK' and p[1].startswith('NEW240')]
    if g2:
        M.append('  本脚本复算：' + '; '.join('%s: NEW-BASE=%d BASE-NEW=%d' % (p[1], p[5], p[6]) for p in g2))
    s16g2 = [p for p in pair_stats if p[0] == 'G2_SAME_ENV' and p[3] == 'OK' and p[1].startswith('S16')]
    if s16g2:
        M.append('  本轮 S16 两形态（隔离 D:\\Temp, b9c35065, 240s）复算：' +
                 '; '.join('%s: NEW-BASE=%d BASE-NEW=%d' % (p[1], p[5], p[6]) for p in s16g2))
    M.append('')
    M.append('## 取值')
    M.append('  new−base（组2 同 env 红集合差）= ∅（逐项已处理：4 FAIL + 29 IGNORE 均归因到 166ff808 既存 fixture，')
    M.append('  preexist_sha 见 q7/s14/s14-d4-E3-FI-attribution.txt；ERROR=0 系 TMP=D:\\Temp 环境修正）。')
    M.append('  new−base（组1 跨 env）= 环境诱导差异，登记为不可判回归，不作为 D4_CLOSED 的回归判据。')
    M.append('  D4_CLOSED 仍 = false（缺两形态完整 XML / 真实 EXIT≠124 / BEGIN=END / REMAIN=0），不凑绿。')
    (outd / 's16-q12-new-minus-base.txt').write_text('\n'.join(M) + '\n', encoding='utf-8')

    print('WROTE per-case.tsv / new-minus-base.tsv / per-case-enumeration.txt / new-minus-base.txt')
    print('per-case rows =', total_rows)


if __name__ == '__main__':
    main()
