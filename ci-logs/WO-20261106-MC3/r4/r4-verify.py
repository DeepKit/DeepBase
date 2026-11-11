#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
MC3 S26 裁定件 §5 派单 R-4 · 可复算采集脚本（开发乙）

用法:
  python r4-verify.py --phase before     # 立法前基线（必须在改 .gitattributes 之前跑）
  python r4-verify.py --phase after      # 立法后终态（默认只写 .tmp 探针，不改交付件）
  python r4-verify.py --check-manifest  # 双口径锚独立复算（只读）
  python r4-verify.py --phase after --emit-delivery   # 显式重写 r4 交付锚（默认关闭）
  python r4-verify.py --phase after --table-out <path>  # 另存逐件表（P-2 用 .txt，不新增 .tsv）

性质:
  - 只读仓库 tracked 内容；默认只写 .tmp 探针，不覆盖任何已入库证据正文。
  - 隔离探针固定在 <repo>/.tmp/mc3-s26-r4-probe/，被 .gitignore:138 .tmp/ 覆盖，
    不进交付面、不作证据源；此处仅用于「复算机 core.autocrlf 重取」的隔离复现。
  - 不改任何已入库正文，不做全库 checkout / renormalize。
  - 输出为采集读数，不是判据 PASS；结论一律 REQUEST_RULING 交主控裁定。

R-5 P-1 根因闭环（2026-11-11）:
  原先 replay() 用 shutil.rmtree + os.remove 清旧探针，在本机触发环境 safe-delete 守卫
  （删 z:\Temp 报 EPERM），`--phase after` 在 [2] 首行中断 EXIT=1。现改为「每次运行唯一
  探针目录 + 唯一索引名，不删除任何文件」，并把交付件写入改为默认关闭的 --emit-delivery，
  使 --phase after 成为只读可重建入口（只写 .tmp）。读数逻辑未改。
"""
import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
# r4 -> WO-20261106-MC3 -> ci-logs -> <repo root>
REPO = os.path.abspath(os.path.join(HERE, '..', '..', '..'))
PROBE = os.path.join(REPO, '.tmp', 'mc3-s26-r4-probe')
MANIFEST_REL = 'ci-logs/WO-20261106-MC3/s26/MANIFEST-sha256.txt'
DUAL_REL = 'ci-logs/WO-20261106-MC3/r4/r4-5-MANIFEST-dual-sha256.txt'
TABLE_REL = 'ci-logs/WO-20261106-MC3/r4/r4-4-tsv-36-table.tsv'
ANCHOR_RE = re.compile(rb'^([0-9a-f]{64}) \*(.+)$')

# Windows 上 sys.stdout 默认把 \n 转成 \r\n；证据 .txt 件受 `*.txt text eol=lf` 约束，
# git add 会把 CRLF 归一成 LF 入 blob，导致「工作树字节 != blob」，且 MANIFEST 在复算机
# 重取（LF）时会 3 条 FAILED —— 即 R-4 自己复刻了它要闭环的缺陷。
# 固定 stdout 为 UTF-8 + LF，使复跑输出的证据文件与 blob 口径一致；只改编码/行尾，
# 不改任何读数逻辑。重定向到文件时 Windows 默认用 cp936(GBK)，故显式指定 utf-8。
# （R-4 第二笔修正提交：v1 生成的三件原件已做纯行尾归一，字符内容零改动。）
if hasattr(sys.stdout, 'reconfigure'):
    sys.stdout.reconfigure(encoding='utf-8', newline='\n')


def fwd(p):
    return p.replace('\\', '/')


def git(*args, env=None):
    e = os.environ.copy()
    if env:
        e.update(env)
    return subprocess.run(['git', *args], cwd=REPO, env=e, capture_output=True)


def sha(b):
    return hashlib.sha256(b).hexdigest()


def now():
    return datetime.datetime.now().astimezone().strftime('%Y-%m-%d %H:%M:%S %z')


def show_cmd(label, p):
    print('  $ ' + label)
    print('  EXIT=%d' % p.returncode)
    if p.stdout:
        print('  STDOUT: ' + p.stdout.decode('utf-8', 'replace').rstrip().replace('\n', '\n          '))
    if p.stderr:
        print('  STDERR: ' + p.stderr.decode('utf-8', 'replace').rstrip().replace('\n', '\n          '))


def load_manifest():
    out = {}
    with open(os.path.join(REPO, *MANIFEST_REL.split('/')), 'rb') as f:
        for ln in f.read().splitlines():
            m = ANCHOR_RE.match(ln)
            if m:
                out[m.group(2).decode('utf-8')] = m.group(1).decode('ascii')
    return out


def manifest_bytes(anchors, only_tsv=False):
    keys = sorted(k for k in anchors if (k.endswith('.tsv') if only_tsv else True))
    return b'\n'.join(
        ('%s *%s' % (anchors[k], k)).encode('utf-8') for k in keys
    ) + b'\n'


def replay(phase, val, tag, anchors):
    """隔离索引 + core.autocrlf=<val> checkout-index，复现复算机重取。

    R-5 P-1：每次运行用唯一目录/索引名，不删除任何已有文件 —— 旧实现 rmtree/os.remove
    会撞环境 safe-delete 守卫（z:\\Temp EPERM），导致 --phase after 在 [2] 首行中断。
    """
    run_id = '%s-%s-%s-%d' % (phase, tag, time.strftime('%Y%m%d%H%M%S'), os.getpid())
    idx = fwd(os.path.join(PROBE, 'index.%s' % run_id))
    dst_dir = os.path.join(PROBE, 'replay', run_id)
    dst = fwd(dst_dir) + '/'
    for rel in anchors:
        os.makedirs(os.path.join(dst_dir, *rel.split('/')[:-1]), exist_ok=True)
    env = {'GIT_INDEX_FILE': idx}
    r1 = git('read-tree', 'HEAD', env=env)
    show_cmd('GIT_INDEX_FILE=%s git read-tree HEAD' % idx, r1)
    r2 = git('-c', 'core.autocrlf=' + val, 'checkout-index', '-f',
             '--prefix=' + dst, '--', *sorted(anchors), env=env)
    show_cmd('GIT_INDEX_FILE=%s git -c core.autocrlf=%s checkout-index -f '
             '--prefix=%s -- <15 files>' % (idx, val, dst), r2)
    if r1.returncode or r2.returncode:
        print('  [FATAL] 重取失败，本组读数不可用')
        return None, None

    res = {}
    for rel in anchors:
        fp = os.path.join(dst_dir, *rel.split('/'))
        with open(fp, 'rb') as f:
            b = f.read()
        res[rel] = {'bytes': len(b), 'cr': b.count(b'\r'), 'sha': sha(b),
                    'match': sha(b) == anchors[rel]}

    # sha256sum -c 原件（真实子进程，stdout 原样打印）
    for label, subset in (('3 件 .tsv', True), ('全部 15 件', False)):
        cp = subprocess.run(['sha256sum', '-c', '-'], cwd=dst_dir,
                            input=manifest_bytes(anchors, only_tsv=subset),
                            capture_output=True)
        print('  $ (cd %s && sha256sum -c -)   # %s' % (fwd(dst_dir), label))
        print('  sha256sum EXIT=%d' % cp.returncode)
        txt = (cp.stdout + cp.stderr).decode('utf-8', 'replace').rstrip()
        for line in txt.splitlines():
            print('  | ' + line)
    return res, dst_dir


def tsv_table():
    """tracked .tsv 逐件 blobCR / wtCR（字节级，不看 git diff）。"""
    lp = git('-c', 'core.quotepath=false', 'ls-files', '-z', '--', '*.tsv')
    paths_b = [x for x in lp.stdout.split(b'\0') if x]
    eol_map = {}
    ep = git('-c', 'core.quotepath=false', 'ls-files', '--eol', '--', '*.tsv')
    for ln in ep.stdout.splitlines():
        if b'\t' not in ln:
            continue
        meta, rel = ln.split(b'\t', 1)
        parts = meta.split()
        eol_map[rel.decode('utf-8')] = parts[1].decode('ascii') if len(parts) > 1 else '?'
    rows = []
    for pb in paths_b:
        rel = pb.decode('utf-8')
        bp = git('show', 'HEAD:' + rel)
        bb = bp.stdout
        with open(os.path.join(REPO, *rel.split('/')), 'rb') as f:
            wb = f.read()
        rows.append({
            'path': rel,
            'blob_bytes': len(bb), 'blob_cr': bb.count(b'\r'), 'blob_lf': bb.count(b'\n'),
            'blob_sha': sha(bb),
            'wt_bytes': len(wb), 'wt_cr': wb.count(b'\r'), 'wt_lf': wb.count(b'\n'),
            'wt_sha': sha(wb), 'lsfiles_eol': eol_map.get(rel, '?'),
            'blob_rc': bp.returncode,
        })
    rows.sort(key=lambda r: r['path'].encode('utf-8'))
    return rows


def write_table(rows, out_path, comments=()):
    head = 'path\tblob_bytes\tblobCR\tblobLF\tblob_sha256\twt_bytes\twtCR\twtLF\twt_sha256\tlsfiles_eol'
    lines = list(comments) + [head]
    for r in rows:
        lines.append('\t'.join(str(r[k]) for k in (
            'path', 'blob_bytes', 'blob_cr', 'blob_lf', 'blob_sha',
            'wt_bytes', 'wt_cr', 'wt_lf', 'wt_sha', 'lsfiles_eol')))
    with open(out_path, 'wb') as f:
        f.write(('\n'.join(lines) + '\n').encode('utf-8'))
    return head


def write_dual(anchors, out_path):
    lines = [
        '# R-4.5 双口径锚（新增补证件；不改 S26 MANIFEST-sha256.txt 正文）',
        '# 格式: <blob_sha256> <worktree_sha256> *<path>',
        '# blob 口径复算: git show HEAD:<path> | sha256sum',
        '# 工作树口径复算: sha256sum <path>',
        '# 复算脚本: python ci-logs/WO-20261106-MC3/r4/r4-verify.py --check-manifest',
    ]
    for rel in sorted(anchors, key=lambda s: s.encode('utf-8')):
        bp = git('show', 'HEAD:' + rel)
        with open(os.path.join(REPO, *rel.split('/')), 'rb') as f:
            w = f.read()
        lines.append('%s %s *%s' % (sha(bp.stdout), sha(w), rel))
    with open(out_path, 'wb') as f:
        f.write(('\n'.join(lines) + '\n').encode('utf-8'))


def check_manifest():
    rows = []
    with open(os.path.join(REPO, *DUAL_REL.split('/')), 'rb') as f:
        for ln in f.read().splitlines():
            if ln.startswith(b'#') or not ln.strip():
                continue
            m = re.match(rb'^([0-9a-f]{64}) ([0-9a-f]{64}) \*(.+)$', ln)
            if m:
                rows.append((m.group(1).decode(), m.group(2).decode(), m.group(3).decode('utf-8')))
    print('双口径锚复算  HEAD=%s  TIME=%s' % (git('rev-parse', 'HEAD').stdout.decode().strip(), now()))
    print('$ python r4-verify.py --check-manifest')
    ok_b = ok_w = 0
    for ba, wa, rel in rows:
        bp = git('show', 'HEAD:' + rel)
        b_ok = sha(bp.stdout) == ba
        with open(os.path.join(REPO, *rel.split('/')), 'rb') as f:
            w_ok = sha(f.read()) == wa
        ok_b += b_ok
        ok_w += w_ok
        print('  %-4s %-4s %s' % ('BLOB_OK' if b_ok else 'BLOB_BAD',
                                  'WT_OK' if w_ok else 'WT_BAD', rel))
    print('BLOB 口径 : %d/%d OK' % (ok_b, len(rows)))
    print('WORKTREE 口径 : %d/%d OK' % (ok_w, len(rows)))
    print('CHECK_DONE / 不自报 PASS')
    return 0 if (ok_b == len(rows) and ok_w == len(rows)) else 1


def four_constants():
    tracked = set(git('ls-files', '-z').stdout.split(b'\0'))
    names = [b'noise-baseline.json', b'pas_encoding_baseline.json', b'.gitignore', b'AGENTS.md']
    out = []
    for n in names:
        if n in tracked:
            rel = n
        else:
            cands = sorted(x for x in tracked if x.rsplit(b'/', 1)[-1] == n)
            rel = cands[0] if cands else None
        if not rel:
            out.append((n.decode(), 'NOT_FOUND'))
            continue
        with open(os.path.join(REPO, *rel.decode('utf-8').split('/')), 'rb') as f:
            out.append((rel.decode('utf-8'), sha(f.read())[:12]))
    return out


def conservation():
    names = [x for x in git('diff', '--name-only').stdout.splitlines() if x]
    excl_debt = sorted(x for x in names if x != b'docs/debt.md')
    simple = sha(b'\n'.join(excl_debt) + b'\n') if excl_debt else ''
    excl = {b'docs/debt.md', b'.gitattributes'}
    fixed = sorted(x for x in excl_debt if x not in excl)
    fixed_hash = sha(b'\n'.join(fixed) + b'\n') if fixed else ''
    sa = sd = fa = fd = 0
    for ln in git('diff', '--numstat').stdout.splitlines():
        parts = ln.split(b'\t')
        if len(parts) < 3:
            continue
        try:
            a = 0 if parts[0] == b'-' else int(parts[0])
            d = 0 if parts[1] == b'-' else int(parts[1])
        except ValueError:
            continue
        sa += a
        sd += d
        if parts[2] != b'.gitattributes':
            fa += a
            fd += d
    wt_count = len(git('worktree', 'list').stdout.splitlines())
    mb = git('merge-base', '--is-ancestor', 'd92a0703', 'master')
    debt_diff = len(git('diff', '--numstat', '--', 'docs/debt.md').stdout.strip())
    return {
        'simple_count': len(excl_debt), 'simple_hash': simple,
        'fixed_count': len(fixed), 'fixed_hash': fixed_hash,
        'simple_numstat': '+%d -%d' % (sa, sd), 'fixed_numstat': '+%d -%d' % (fa, fd),
        'worktrees': wt_count, 'merge_base_exit': mb.returncode,
        'debt_diff_bytes': debt_diff,
        'staged': len(git('diff', '--cached', '--name-only').stdout.strip().splitlines())
        if git('diff', '--cached', '--name-only').stdout.strip() else 0,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--phase', choices=['before', 'after'])
    ap.add_argument('--check-manifest', action='store_true')
    ap.add_argument('--emit-delivery', action='store_true',
                    help='显式重写 r4 交付锚（默认只写 .tmp 探针，不改已入库证据正文）')
    ap.add_argument('--table-out', default=None,
                    help='逐件表另存路径（相对仓库根解析；.txt 不新增 tracked .tsv）')
    opt = ap.parse_args()
    if opt.check_manifest:
        return check_manifest()
    if not opt.phase:
        ap.error('需要 --phase before|after 或 --check-manifest')

    phase = opt.phase
    head = git('rev-parse', 'HEAD').stdout.decode().strip()
    print('=' * 78)
    print('R-4 可复算采集  PHASE=%s' % phase.upper())
    print('TIME_BEGIN = %s' % now())
    print('REPO = %s' % REPO)
    print('HEAD = %s' % head)
    print('core.autocrlf = %s' % git('config', '--get', 'core.autocrlf').stdout.decode().strip())
    print('命令原文均以  $  开头；子进程 stdout/stderr 原文以  |  开头；EXIT 逐条给出。')
    print('=' * 78)

    ga = git('diff', '--numstat', '--', '.gitattributes')
    print('\n[0] .gitattributes 立法状态')
    print('  $ git diff --numstat -- .gitattributes')
    print('  = %r' % ga.stdout.decode('utf-8', 'replace').strip())
    print('  $ git check-attr text eol -- <3 件 s26 .tsv>')
    show_cmd('git check-attr', git('check-attr', 'text', 'eol', '--',
        'ci-logs/WO-20261106-MC3/s26/r1-48-cases.tsv',
        'ci-logs/WO-20261106-MC3/s26/r1-48-attribution.tsv',
        'ci-logs/WO-20261106-MC3/s26/r2-eol-table.tsv'))

    anchors = load_manifest()
    print('\n[1] MANIFEST 锚 = %d 件  (%s)' % (len(anchors), MANIFEST_REL))

    print('\n[2] R-4.2 / R-4.5 隔离重取 A/B（core.autocrlf 双取值）')
    all_res = {}
    for val, tag in (('true', 'autocrlf-true'), ('false', 'autocrlf-false')):
        print('\n  --- core.autocrlf=%s ---' % val)
        res, _ = replay(phase, val, tag, anchors)
        all_res[val] = res
        if res:
            tsv = [(k, v) for k, v in res.items() if k.endswith('.tsv')]
            print('  3 件 .tsv 逐件读数:')
            for k, v in sorted(tsv):
                print('    %-58s CR=%-3d bytes=%-6d sha=%s MATCH=%s'
                      % (k.split('/')[-1], v['cr'], v['bytes'], v['sha'][:12], v['match']))
            print('  TSV3_MATCH = %d/3 ; ALL15_MATCH = %d/15'
                  % (sum(v['match'] for _, v in tsv), sum(v['match'] for v in res.values())))

    os.makedirs(PROBE, exist_ok=True)
    if opt.emit_delivery:
        table_out = os.path.join(REPO, *TABLE_REL.split('/'))
        dual_out = os.path.join(REPO, *DUAL_REL.split('/'))
        table_comments = ()
    else:
        table_out = os.path.join(PROBE, 'r5-4-tsv-table.tsv')
        dual_out = os.path.join(PROBE, 'r5-5-MANIFEST-dual-sha256.txt')
        table_comments = ()
    if opt.table_out:
        table_out = os.path.abspath(opt.table_out)
        table_comments = (
            '# R-5 P-2 逐件表：域 = 终态 tracked .tsv；立法前域为 36 件',
            '# 采集: git -c core.quotepath=false ls-files -z -- "*.tsv" ; git show HEAD:<f> ; open(<f>,"rb")',
            '# 时点: %s  HEAD=%s' % (now(), head),
            '# 本件为 .txt（TSV 内容），不新增 tracked .tsv，避免定义域继续漂移',
        )

    print('\n[3] R-4.4 全库 tracked .tsv 逐件 blobCR / wtCR')
    rows = tsv_table()
    write_table(rows, table_out, table_comments)
    blob_lf = sum(1 for r in rows if r['blob_cr'] == 0)
    wt_cr_pos = [r for r in rows if r['wt_cr'] > 0]
    wt_mixed = [r for r in rows if r['lsfiles_eol'].startswith('w/mixed')]
    print('  $ git -c core.quotepath=false ls-files -z -- "*.tsv" ; git show HEAD:<f> ; open(<f>,"rb")')
    print('  TRACKED_TSV = %d' % len(rows))
    print('  BLOB_LAYER_LF = %d/%d (blobCR=0)' % (blob_lf, len(rows)))
    print('  WT_CR_POSITIVE = %d 件（wtCR>0）' % len(wt_cr_pos))
    for r in wt_cr_pos:
        print('    wtCR=%-5d %-9s %s' % (r['wt_cr'], r['lsfiles_eol'], r['path']))
    print('  WT_MIXED = %d 件' % len(wt_mixed))
    print('  BLOB_RC_NONZERO = %d' % sum(1 for r in rows if r['blob_rc'] != 0))
    print('  逐件全表见 %s' % fwd(table_out))

    print('\n[4] R-4.5 双口径锚')
    write_dual(anchors, dual_out)
    print('  $ python r4-verify.py --check-manifest  ->  见 r4-5-manifest-replay.txt')
    print('  双口径锚写入 = %s%s' % (fwd(dual_out), '' if opt.emit_delivery else '（探针，未改交付件）'))

    print('\n[5] 守恒（简单口径 / 固定成员口径）')
    c = conservation()
    print('  $ git diff --name-only | grep -v "^docs/debt.md$" | LC_ALL=C sort | sha256sum')
    print('  简单口径     : %d 件 / %s / %s' % (c['simple_count'], c['simple_hash'], c['simple_numstat']))
    print('  固定成员口径 : %d 件 / %s / %s' % (c['fixed_count'], c['fixed_hash'], c['fixed_numstat']))
    print('  worktrees=%d / merge-base EXIT=%d / debt diff bytes=%d / staged=%d'
          % (c['worktrees'], c['merge_base_exit'], c['debt_diff_bytes'], c['staged']))
    print('  $ sha256sum <四常量工作树字节>')
    for rel, h in four_constants():
        print('    %-58s %s' % (rel, h))

    print('\n[6] 立法前/后 blob 不变对照')
    snap = os.path.join(PROBE, 'blob-sha-baseline.json')
    if phase == 'before':
        os.makedirs(PROBE, exist_ok=True)
        with open(snap, 'w', encoding='utf-8') as f:
            json.dump({'tsv': {r['path']: r['blob_sha'] for r in rows},
                       'head': git('rev-parse', 'HEAD').stdout.decode().strip()}, f, indent=1)
        print('  已写隔离基线快照（探针，不作证据源）: %s' % fwd(snap))
    else:
        if os.path.exists(snap):
            with open(snap, encoding='utf-8') as f:
                base = json.load(f)
            base_set = base['tsv']
            added = [r['path'] for r in rows if r['path'] not in base_set]
            diff = [r['path'] for r in rows
                    if r['path'] in base_set and base_set[r['path']] != r['blob_sha']]
            print('  立法前快照 HEAD = %s' % base['head'])
            print('  立法前域 = %d 件 ; 终态域 = %d 件 ; 新增件 = %d'
                  % (len(base_set), len(rows), len(added)))
            for p in added:
                print('    ADDED ' + p)
            print('  既有件 blob sha 变化件数 = %d' % len(diff))
            for p in diff:
                print('    CHANGED ' + p)
        else:
            print('  [OPEN] 未找到立法前快照，blob 不变项无法在本脚本内闭环')

    print('\nTIME_END = %s' % now())
    print('COLLECT_DONE / 仅为采集读数，不自报 PASS；结论 REQUEST_RULING')
    return 0


if __name__ == '__main__':
    sys.exit(main())
