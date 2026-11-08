"""A-1 第 44 件决定性探针：Overlay:TColor 原式 A / 新式 B，跨范围检查配置。

主判据表 = A/B x [配置① 门禁默认, 配置② dproj 等价(-$R+)]。
附加两格用于暴露 dcc64 开关错配：
  配置②a = 裁定件字面 -VR+（帮助显示为 Generate remote debug (RSM)）
  配置①b = 显式 -$R-（验证门禁默认确实等价 R-）
每个探针用 {$IFOPT R+} 自证编译器实际范围检查状态。
"""
import subprocess, pathlib, hashlib, json, os, sys, datetime

ROOT = pathlib.Path(r'D:\_Progs\02Business\DeepBase')
DCC64 = r'D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe'
PROBE = ROOT / 'ci-logs' / 'WO-20261106-MC3' / 's21' / 'pollution' / 'probe'
OUTROOT = ROOT / '.tmp' / 's21' / 'probe-out'

CONFIGS = [
    ('01-gate-default',  [],         '门禁面：check_build.js 直调 dcc64，无任何范围检查开关'),
    ('02a-literal-VR+',  ['-VR+'],   '裁定件字面：加 -VR+'),
    ('02b-semantic-R+',  ['-$R+'],   '.dproj DCC_RangeChecking=true 的真实等价开关'),
    ('01b-explicit-R-',  ['-$R-'],   '对照：显式关闭，验证配置①默认就是 R-'),
]
PROBES = ['ProbeOverlayA.dpr', 'ProbeOverlayB.dpr']


def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def main():
    OUTROOT.mkdir(parents=True, exist_ok=True)
    rows = []
    for cfg, extra, desc in CONFIGS:
        for pr in PROBES:
            tag = cfg + '_' + pr.replace('.dpr', '')
            out = OUTROOT / tag
            out.mkdir(parents=True, exist_ok=True)
            args = ['-Q', '-B', '-CC', '-E' + str(out), '-N0' + str(out)] + extra + [str(PROBE / pr)]
            env = dict(os.environ)
            env['TMP'] = env['TEMP'] = env['TMPDIR'] = str(out)
            try:
                c = subprocess.run([DCC64] + args, cwd=str(out), env=env,
                                   capture_output=True, text=True, timeout=180)
                c_out, c_err, c_rc = c.stdout, c.stderr, c.returncode
            except Exception as e:
                c_out, c_err, c_rc = '', 'SPAWN_ERROR: %r' % (e,), -99
            exe = out / pr.replace('.dpr', '.exe')
            run_rc = run_out = run_err = None
            exe_sha = ''
            if exe.exists():
                exe_sha = sha256(exe)
                try:
                    r = subprocess.run([str(exe)], cwd=str(out), env=env,
                                       capture_output=True, text=True, timeout=60)
                    run_rc, run_out, run_err = r.returncode, r.stdout, r.stderr
                except Exception as e:
                    run_rc, run_out, run_err = -99, '', 'RUN_ERROR: %r' % (e,)
            (out / 'compile.stdout.txt').write_text(c_out, encoding='utf-8', errors='replace')
            (out / 'compile.stderr.txt').write_text(c_err, encoding='utf-8', errors='replace')
            (out / 'run.stdout.txt').write_text(run_out or '', encoding='utf-8', errors='replace')
            rows.append(dict(cfg=cfg, cfg_args=extra, cfg_desc=desc, probe=pr,
                             compile_args=args, compile_exit=c_rc,
                             compile_stdout=c_out, compile_stderr=c_err,
                             exe_exists=exe.exists(), exe_sha256=exe_sha,
                             run_exit=run_rc, run_stdout=run_out or '', run_stderr=run_err or ''))

    def get(cfg, pr):
        return next(x for x in rows if x['cfg'] == cfg and x['probe'] == pr)

    lines = []
    lines.append('A-1 四格探针结果  TIME=%s' % datetime.datetime.now().astimezone().isoformat())
    lines.append('DCC64=%s' % DCC64)
    lines.append('范围检查开关真相: dcc64 -? => -VR = Generate remote debug (RSM); '
                 '-$<letter><state> 段 R- = Range checking; 故 DCC_RangeChecking=true 等价 -$R+')
    lines.append('')
    lines.append('%-18s %-6s | %-9s %-9s | %-24s | %s' %
                 ('CONFIG', 'PROBE', 'CMP_EXIT', 'RUN_EXIT', 'IFOPT_R_STATE', 'ASSIGN/OVERLAY'))
    lines.append('-' * 110)
    for x in rows:
        ro = x['run_stdout'].strip().replace('\r\n', ' | ').replace('\n', ' | ')
        co = (x['compile_stdout'] + x['compile_stderr']).strip().replace('\r\n', ' | ').replace('\n', ' | ')
        state = 'ON' if 'COMPILER_RANGE_CHECK=ON' in ro else ('OFF' if 'COMPILER_RANGE_CHECK=OFF' in ro else 'N/A(no exe)')
        obs = ro if ro else co[:120]
        lines.append('%-18s %-6s | %-9s %-9s | %-24s | %s' %
                     (x['cfg'], x['probe'].replace('ProbeOverlay', '').replace('.dpr', ''),
                      x['compile_exit'], x['run_exit'], state, obs[:160]))
    lines.append('')
    lines.append('=== 编译诊断（有错误时全文） ===')
    for x in rows:
        diag = (x['compile_stdout'] + x['compile_stderr']).strip()
        if x['compile_exit'] != 0 or ('Error' in diag or 'Warning' in diag or 'F1026' in diag):
            lines.append('[%s %s] EXIT=%s' % (x['cfg'], x['probe'], x['compile_exit']))
            lines.append(diag[:1200])
    lines.append('')
    lines.append('=== 结论（按 A-1 判据） ===')
    a1, b1 = get('01-gate-default', 'ProbeOverlayA.dpr'), get('01-gate-default', 'ProbeOverlayB.dpr')
    a2, b2 = get('02b-semantic-R+', 'ProbeOverlayA.dpr'), get('02b-semantic-R+', 'ProbeOverlayB.dpr')
    a2a = get('02a-literal-VR+', 'ProbeOverlayA.dpr')
    lines.append('配置①: A compile=%s run=%s ; B compile=%s run=%s' %
                 (a1['compile_exit'], a1['run_exit'], b1['compile_exit'], b1['run_exit']))
    lines.append('配置②b: A compile=%s run=%s ; B compile=%s run=%s' %
                 (a2['compile_exit'], a2['run_exit'], b2['compile_exit'], b2['run_exit']))
    lines.append('配置②a(-VR+): A R_STATE=%s ; 若 OFF 则证明 -VR+ 与范围检查无关，字面配置无效' %
                 ('ON' if 'COMPILER_RANGE_CHECK=ON' in a2a['run_stdout'] else 'OFF'))
    a_fail = (a2['compile_exit'] != 0 or a2['run_exit'] not in (0, None)
              or 'ERangeError' in a2['run_stdout'] or 'ERangeError' in a2['run_stderr'])
    b_pass = (b2['compile_exit'] == 0 and b2['run_exit'] == 0
              and 'ASSIGN=OK' in b2['run_stdout'])
    lines.append('A_FAILS_IN_RPLUS=%s  B_PASSES_IN_RPLUS=%s' % (a_fail, b_pass))
    lines.append('VERDICT=%s' % ('COLLECT_AS_FIX (真修复, 原子提交收编)'
                                 if (a_fail and b_pass) else
                                 'NO_BENEFIT (A/B 行为相同, 回退 c5ffc47d + debt)'))
    (PROBE / 'probe-results.txt').write_text('\n'.join(lines) + '\n', encoding='utf-8')
    (PROBE / 'probe-results.json').write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding='utf-8')
    print('\n'.join(lines))


if __name__ == '__main__':
    main()
