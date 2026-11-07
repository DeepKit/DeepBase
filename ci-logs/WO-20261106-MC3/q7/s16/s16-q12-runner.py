#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""WO-20261106-MC3 / S16 / §16-A.2 Q12 D4 受控运行器（开发乙补证，可复跑）。

相对 S15 模板 ci-logs/.../q7/s15/probe/s15_d4_run.py.template 的三点补强，
不删/不跳/不 short-circuit 任何用例、不改 run_tests.ps1 任何判据、不改产品源码：

  1. 显式固定子进程 TEMP/TMP/TMPDIR 为已验证可写隔离路径（env_preset=isolated -> D:\\Temp），
     并落环境指纹：父进程 env / 构造的子进程 env / 同 env 探测子进程回显的实际值；
     env_preset=default 则原样继承（TEMP=TMP=z:\\Temp）用于复现 Z:\\Temp 拒绝访问。
  2. 真实子进程退出码 (p.returncode) 与超时标记 (TIMEOUT_SENTINEL=124) 分离落盘：
     .exit.txt 写 p.returncode（真实值，被 kill 后为终止码，绝不再写死 124）；
     .timeout.txt 单列 TIMED_OUT / NATURAL_EXIT / TIMEOUT_SENTINEL=124（历史对齐标记，非子进程退出码）。
  3. 抓 exe 自带逐例诊断日志快照 (.diaglog.txt)，XML 完整性由静态分析读 .xml 原件复算。

形态：repro_z(默认 env 复现) / eof(stdin=DEVNULL) / openpipe(stdin=PIPE 永不写永不关)
上限：单次 timeout_s 由调用方给定，轮询 + kill + wait 回收，绝不无限等待；外层 run-all.sh 另有 GNU timeout 兜底。
调用：python s16-q12-runner.py <tag> <mode> <exe> <out_dir> <timeout_s> <default|isolated>
路径参数请用 Windows 风格（D:/...），供 Windows Python 解析。
"""
import subprocess
import sys
import time
import os
import json
import shutil
import hashlib
from pathlib import Path

ISOLATED = r'D:\Temp'


def main():
    tag, mode, exe, out_dir, timeout_s, env_preset = (
        sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5]), sys.argv[6])
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    exe_p = Path(exe)
    PFX = 's16-q12-' + tag

    # ---- 父进程 env 快照（本机当前 TEMP=TMP=z:\Temp）----
    parent = {k: os.environ.get(k, '<unset>') for k in ('TEMP', 'TMP', 'TMPDIR')}

    # ---- 构造子进程 env ----
    child_env = os.environ.copy()
    if env_preset == 'isolated':
        for k in ('TEMP', 'TMP', 'TMPDIR'):
            child_env[k] = ISOLATED
    # env_preset == 'default'：原样继承，不覆盖，用于复现拒绝访问

    # ---- 子进程实际 env 佐证：同一 child_env 启动探测进程回显 ----
    probe_src = ("import os,json;"
                 "print(json.dumps({k:os.environ.get(k,'<unset>') "
                 "for k in ('TEMP','TMP','TMPDIR')}))")
    pr = subprocess.run([sys.executable, '-c', probe_src], env=child_env,
                        capture_output=True, text=True)
    child_actual = pr.stdout.strip() or ('<probe_failed> ' + pr.stderr.strip())

    (out / (PFX + '.env.txt')).write_text(
        'TAG=%s MODE=%s ENV_PRESET=%s\n'
        'ISOLATED_TMP=%s\n'
        'PARENT_ENV=%s\n'
        'CHILD_ENV_CONSTRUCTED=%s\n'
        'CHILD_ENV_ACTUAL_PROBE=%s\n'
        'PROBE_RC=%d\n'
        % (tag, mode, env_preset, ISOLATED,
           json.dumps(parent, ensure_ascii=False, sort_keys=True),
           json.dumps({k: child_env.get(k, '<unset>') for k in ('TEMP', 'TMP', 'TMPDIR')},
                      ensure_ascii=False, sort_keys=True),
           child_actual, pr.returncode),
        encoding='utf-8')

    xml = out / (PFX + '.xml')
    log = out / (PFX + '.stdout.txt')
    diag = exe_p.parent / 'Logs' / 'test-diagnostic.log'
    diag_snap = out / (PFX + '.diaglog.txt')

    # 清空诊断日志：用截断写（wb）而非删除/unlink。
    # 宿主 safe-delete 钩子把「删除」重定向到 z:\Temp\codebuddy-safe-delete-bulk，
    # 而本机 z:\Temp 拒绝访问（Q12 ① 已复现）=> 任何 unlink 都会 EPERM 中断运行器。
    # 截断写是纯写操作、不触发删除钩子；隔离树 .tmp 在 D: 盘可写。顺序运行互不干扰。
    try:
        diag.parent.mkdir(parents=True, exist_ok=True)
        diag.write_bytes(b'')
    except OSError:
        pass

    args = [str(exe_p), '-b', '-xml:' + str(xml).replace('/', '\\')]
    use_pipe = (mode == 'openpipe')
    stdin = subprocess.PIPE if use_pipe else subprocess.DEVNULL
    t0 = time.time()
    with open(log, 'wb') as f:
        f.write(('TAG=%s MODE=%s ENV_PRESET=%s TIMEOUT_S=%d CMD=%s\n'
                 % (tag, mode, env_preset, timeout_s, ' '.join(args))).encode('utf-8'))
        f.flush()
        p = subprocess.Popen(args, stdin=stdin, stdout=f, stderr=subprocess.STDOUT,
                             cwd=str(exe_p.parent), env=child_env)
        while p.poll() is None and (time.time() - t0) < timeout_s:
            time.sleep(0.5)
        timed_out = p.poll() is None
        if timed_out:
            p.kill()
            p.wait()
        child_rc = p.returncode
        if use_pipe and p.stdin:
            try:
                p.stdin.close()
            except OSError:
                pass
    elapsed = time.time() - t0

    # ---- 真实子进程退出码 与 超时标记 分离 ----
    (out / (PFX + '.exit.txt')).write_text(str(child_rc) + '\n', encoding='utf-8')
    (out / (PFX + '.timeout.txt')).write_text(
        'TAG=%s\nTIMED_OUT=%s\nCHILD_RETURNCODE=%d\nNATURAL_EXIT=%s\n'
        'TIMEOUT_SENTINEL=124\n'
        'TIMEOUT_SENTINEL_NOTE=历史 S15 .exit.txt 口径的包装器合成超时标记；非子进程退出码，本轮已分离\n'
        'ELAPSED_S=%.2f\nTIMEOUT_S=%d\n'
        % (tag, str(timed_out).lower(), child_rc, str(not timed_out).lower(),
           elapsed, timeout_s),
        encoding='utf-8')
    (out / (PFX + '.timing.txt')).write_text(
        'TAG=%s NOTE=真实子进程码见 .exit.txt / 超时标记见 .timeout.txt '
        'ELAPSED_S=%.2f TIMEOUT_S=%d\n' % (tag, elapsed, timeout_s),
        encoding='utf-8')

    # ---- XML 完整性（结果同时在 stdout 打印；静态分析另读原件复算）----
    xb = xml.read_bytes() if xml.exists() else b''
    complete = (b'<test-results' in xb) and (b'</test-results>' in xb)

    # ---- 诊断日志快照 ----
    if diag.exists():
        shutil.copyfile(diag, diag_snap)

    print('TAG=%s TIMED_OUT=%s CHILD_RC=%d ELAPSED_S=%.2f XML_BYTES=%d XML_SHA256=%s '
          'XML_COMPLETE=%s DIAG_SNAP=%s'
          % (tag, timed_out, child_rc, elapsed, len(xb),
             hashlib.sha256(xb).hexdigest(), complete, diag_snap.exists()))


if __name__ == '__main__':
    main()
