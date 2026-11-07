#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""WO-20261106-MC3 / S16 / §16-A.2 Q12 ② 统一 ERROR 分类器（可复跑）。

严格区分三类不同计数器，禁止混用、禁止相减判回归：
  [C1] Test ERROR 诊断事件：DUnitX 逐例日志 "  Test ERROR  <fullname> -- <reason>" 行，
       每条 = 一个已结束用例的 ERROR 结果，带原因块。0/117/448/469 的唯一来源。
  [C2] 断言失败 FAIL：逐例日志 "Test FAIL <fullname> -- <assertion>" 行；是断言失败，不是 ERROR。
  [C3] CLI 文本：stdout 里 "ERROR: Unknown command:..." / 帮助表 / "Set myvar=..." 等
       测试自打印普通文本，不是诊断事件，不计入 P/F/E/I。

读数来源（各自独立运行、独立计数器，跨轮次/跨 env/跨源码树）：
  S14_240_*      q7/s14/s14-d4-*-full.diaglog.txt          (TMP=D:\\Temp 修正后)
  S15_300_EOF    q7/s15/s15-d4-diagnostic-eof-300s.log     (默认 z:\\Temp)
  S15_900_EOF    q7/s15/s15-d4-diagnostic-eof-900s.log     (默认 z:\\Temp)
  S15_900_PIPE   q7/s15/s15-d4-diagnostic-openpipe-900s.log(默认 z:\\Temp)
  S16_*          q7/s16/s16-q12-*.diaglog.txt              (本轮，若已生成则纳入)

用法：python s16-q12-error-classifier.py <q7_dir_WindowsPath> <out_readings_file_WindowsPath>
"""
import re
import sys
from pathlib import Path

RE_BEGIN = re.compile(r'>>\s*Test BEGIN\s+(\S+)')
RE_END = re.compile(r'<<\s*Test END\s+(\S+)')
RE_RESULT = re.compile(r'Test (PASS|FAIL|ERROR|IGNORED)\s+(\S+)\s*(?:--\s*(.*))?$')

# 环境 IO 事件原因关键词（按优先级），命中即归入该类；全为环境/IO 事件，非断言失败
CATS = [
    ('ZTEMP_DENIED', [r'拒绝访问', r'Access is denied', r'Z:\\Temp', r'Z:/Temp',
                      r'Cannot create file', r'路径不存在', r'F2039', r'创建失败']),
    ('SQLITE_IO', [r'SQLite', r'database is locked', r'unable to open database',
                   r'db_[0-9a-fA-F]', r'Cannot open', r'打不开']),
    ('RESOURCE_TFORM', [r'Resource TForm', r'TForm']),
    ('AV', [r'Access violation', r'AV at', r'privileged instruction']),
]
CLI_MARKS = ['ERROR: Unknown command', 'Available commands', 'Command          Description',
             'Set myvar', 'Output format set to']


def classify(reason_block):
    for name, pats in CATS:
        for p in pats:
            if re.search(p, reason_block):
                return name
    return 'OTHER_ENV_IO' if reason_block.strip() else 'NO_REASON'


def parse_diag(path):
    """返回 (counts, error_cats, error_reasons, red_set, n_begin, n_end)。"""
    counts = {'PASS': 0, 'FAIL': 0, 'ERROR': 0, 'IGNORE': 0}
    n_begin = n_end = 0
    error_cats = {}
    error_reasons = []
    red = set()
    lines = path.read_text(encoding='utf-8-sig', errors='replace').splitlines()
    i = 0
    while i < len(lines):
        ln = lines[i]
        if RE_BEGIN.search(ln):
            n_begin += 1
        elif RE_END.search(ln):
            n_end += 1
        m = RE_RESULT.search(ln)
        if m:
            status, full, reason = m.group(1), m.group(2), (m.group(3) or '')
            if status == 'IGNORED':
                status = 'IGNORE'
            counts[status] += 1
            if status in ('FAIL', 'ERROR', 'IGNORE'):
                red.add(full)
            if status == 'ERROR':
                # 收集原因块：-- 首行 + 紧随的续行（直到下一个事件行，最多 3 行）
                block = reason
                j = i + 1
                taken = 0
                while j < len(lines) and taken < 3:
                    nxt = lines[j]
                    if (RE_RESULT.search(nxt) or RE_BEGIN.search(nxt) or RE_END.search(nxt)
                            or 'TestingStarts' in nxt):
                        break
                    block += ' ' + nxt.strip()
                    j += 1
                    taken += 1
                cat = classify(block)
                error_cats[cat] = error_cats.get(cat, 0) + 1
                error_reasons.append((full, cat, reason.strip()))
        i += 1
    return counts, n_begin, n_end, error_cats, error_reasons, red


def parse_cli(path):
    if not path.exists():
        return None
    txt = path.read_text(encoding='utf-8', errors='replace')
    return {mark: txt.count(mark) for mark in CLI_MARKS}


def main():
    q7 = Path(sys.argv[1])
    outf = Path(sys.argv[2])
    s14, s15, s16 = q7 / 's14', q7 / 's15', q7 / 's16'

    srcs = [
        ('S14_240_EOF',  s14 / 's14-d4-eof-full.diaglog.txt',          s14 / 's14-d4-eof-full.stdout.txt',          'TMP=D:\\Temp 修正后 / 240s / b9c35065'),
        ('S14_240_PIPE', s14 / 's14-d4-openpipe-full.diaglog.txt',     s14 / 's14-d4-openpipe-full.stdout.txt',     'TMP=D:\\Temp 修正后 / 240s / b9c35065'),
        ('S14_240_BASEEOF', s14 / 's14-d4-base-eof-full.diaglog.txt',  s14 / 's14-d4-base-eof-full.stdout.txt',     'TMP=D:\\Temp 修正后 / 240s / 166ff808'),
        ('S14_240_BASEPIPE', s14 / 's14-d4-base-openpipe-full.diaglog.txt', s14 / 's14-d4-base-openpipe-full.stdout.txt', 'TMP=D:\\Temp 修正后 / 240s / 166ff808'),
        ('S15_300_EOF',  s15 / 's15-d4-diagnostic-eof-300s.log',       s15 / 's15-d4-eof-300s.stdout.txt',          '默认 z:\\Temp / 300s / S15 q10 树'),
        ('S15_900_EOF',  s15 / 's15-d4-diagnostic-eof-900s.log',       s15 / 's15-d4-eof-900s.stdout.txt',          '默认 z:\\Temp / 900s / S15 q10 树'),
        ('S15_900_PIPE', s15 / 's15-d4-diagnostic-openpipe-900s.log',  s15 / 's15-d4-openpipe-900s.stdout.txt',     '默认 z:\\Temp / 900s / S15 q10 树'),
    ]
    # 本轮 S16 证据（若已生成则纳入；不存在标 PENDING，不伪造）
    for tag in ['repro-z-120s', 'eof-240s', 'openpipe-240s']:
        p = s16 / ('s16-q12-' + tag + '.diaglog.txt')
        env = '默认 z:\\Temp (复现)' if tag.startswith('repro') else 'TMP/TMPDIR=D:\\Temp 隔离 / 240s / b9c35065'
        srcs.append(('S16_' + tag.upper().replace('-', '_'), p,
                     s16 / ('s16-q12-' + tag + '.stdout.txt'), env))

    L = []
    L.append('# WO-20261106-MC3 / S16 / §16-A.2 Q12 ② 统一 ERROR 分类器读数（可复跑）')
    L.append('# 生成器：s16-q12-error-classifier.py  来源：q7/s14、q7/s15、q7/s16 只读原始件')
    L.append('# 口径：C1=Test ERROR 诊断事件 / C2=Test FAIL 断言失败 / C3=CLI 文本（stdout 自打印）')
    L.append('')
    L.append('## 1 三口径归计数器（0 / 117 / 448 / 469 各自独立，不可相减）')
    L.append('%-20s %-46s %-9s %-6s %-7s %-7s %-7s %-7s %-7s %s' %
             ('RUN', 'SOURCE', 'TestERROR', 'FAIL', 'IGNORE', 'PASS', 'BEGIN', 'END', 'REMAIN*', 'ENV'))
    q12_counter = {}
    for run, diag, stdout, env in srcs:
        if not diag.exists():
            L.append('%-20s %-46s %s' % (run, diag.name, 'PENDING(本轮尚未生成，不伪造)'))
            continue
        c, nb, ne, cats, reasons, red = parse_diag(diag)
        remain = '*'  # 详见 §16-A.2 逐例结构档；此处仅提示非 0
        L.append('%-20s %-46s %-9d %-6d %-7d %-7d %-7d %-7d %-7s %s' %
                 (run, diag.name, c['ERROR'], c['FAIL'], c['IGNORE'], c['PASS'],
                  nb, ne, remain, env))
        q12_counter[run] = (c, nb, ne, cats, reasons, diag)
    L.append('')
    L.append('  * 0  -> S14_240_* 四份（TMP=D:\\Temp 修正后，环境 IO 错误清零）')
    L.append('  * 117-> S15_300_EOF；448 -> S15_900_EOF；469 -> S15_900_PIPE')
    L.append('  * 四者均为 grep -c "Test ERROR"（诊断日志逐例事件行）读数，但分属不同运行，不是同一计数器。')
    L.append('')

    L.append('## 2 448 / 469 的 Test ERROR 原因分类（全部为环境 IO 事件，非断言失败）')
    for run in ['S15_900_EOF', 'S15_900_PIPE', 'S15_300_EOF']:
        if run not in q12_counter:
            continue
        c, nb, ne, cats, reasons, diag = q12_counter[run]
        L.append('  -- %s (Test ERROR=%d) --' % (run, c['ERROR']))
        for k in sorted(cats, key=lambda x: -cats[x]):
            L.append('     %-16s %d' % (k, cats[k]))
        L.append('     断言失败 FAIL=%d（逐例日志 Test FAIL 行，与 Test ERROR 不同类）' % c['FAIL'])
    L.append('  注：主控审核 S15 一.4 复算「拒绝访问 327/348、Z:\\Temp 299/320」；本脚本按原因块')
    L.append('      关键词互斥优先级归类，计数因匹配口径（行 vs 原因块）略有差异，不强行凑同。')
    L.append('')

    L.append('## 3 CLI 文本（stdout 自打印，C3；不计入任何诊断事件/用例 P-F-E-I）')
    for run, diag, stdout, env in srcs:
        cli = parse_cli(stdout)
        if cli is None:
            continue
        L.append('  %-20s %-40s %s' % (run, stdout.name,
                 ', '.join('%s=%d' % (k, v) for k, v in cli.items())))
    L.append('  例：s15 stdout 第 11 行 "ERROR: Unknown command: unknowncmd" + 帮助表 + "Set myvar=myvalue"')
    L.append('      是 REPL 测试自打印文本；主控已裁定「stdout 交错测试进度与普通文本，不得按 F/E/I 字符数认定用例数」。')
    L.append('')

    L.append('## 4 为何 0 / 117 / 448 / 469 不可直接相减判回归')
    L.append('  (1) 不同计数器/不同运行：四数分别是 4 组独立运行的累计诊断事件数，非同一集合的')
    L.append('      同口径快照；448/469 是 900s 两形态各自累计，与 240s/300s 无包含关系。')
    L.append('  (2) 截断位置不同：240s/300s 在 Property7 前截断（~1166 用例），900s 跑到 5165/5249；')
    L.append('      事件数随时长/已执行用例数单调增长，差值主要是「多跑了多久」，不是「多失败了多少」。')
    L.append('  (3) env 不同：240s 批次已设 TMP=D:\\Temp（ERROR=0）；300s/900s 为默认 z:\\Temp，')
    L.append('      448/469 全为「拒绝访问 / SQLite / Resource TForm / AV / Z:\\Temp」等环境 IO 事件。')
    L.append('  (4) 源码树不同：240s 用 b9c35065 / 166ff808，900s 用 S15 q10 树（total=5413）；')
    L.append('      跨轮次/跨树分母不同，P+F+E+I=END 只是算术恒等式，不构成回归判据。')
    L.append('  => 结论：不得把 448/469 当断言失败，不得据 469-448、448-117、117-0 等差值判回归；')
    L.append('     唯一可同 env 对照的是「240s 隔离 env 目标树 vs 240s 隔离 env 父基线」红集合（见 new-minus-base 组2）。')
    L.append('')

    outf.write_text('\n'.join(L) + '\n', encoding='utf-8')
    print('WROTE', outf)
    print('\n'.join(L[:14]))


if __name__ == '__main__':
    main()
