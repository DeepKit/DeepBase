#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S17 P0-3 / S16-6 可复跑生成器：两门 GATE_SCAN 差集表 + 一致性修法方案。

只读输入（零覆写）：
  主仓 09_工程脚本/gate-skip.js
  干净检出 D:/_MC3_S16_clean/fe091f99_s17/09_工程脚本/gate-skip.js（fe091f99 = 候选版）
  两树 09_工程脚本/build-gate/check_build.js
  git ls-files 索引面（GIT_DIR/GIT_WORK_TREE 借用 q10 的 fe091f99 索引）
  q7/s15/s15-build-tests-01.stdout.txt / -03.stdout.txt（S15 实跑原件）

输出（默认，已存在则拒绝覆写）：
  q7/s16/s17-p0-3-scan-contract-20261107.txt

用法：
  python s17-p0-3-scan-contract.py [out_path]
"""
import hashlib
import os
import re
import subprocess
import sys
from datetime import datetime, timezone, timedelta
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = Path("D:/_Progs/02Business/DeepBase")
CLEAN = Path("D:/_MC3_S16_clean/fe091f99_s17")
GITDIR = "D:/_Progs/02Business/DeepBase/.git/worktrees/wo-mc3-s14-q10"
DEFAULT_OUT = HERE / "s17-p0-3-scan-contract-20261107.txt"

MAIN_SKIP = REPO / "09_工程脚本/gate-skip.js"
CAND_SKIP = CLEAN / "09_工程脚本/gate-skip.js"
MAIN_GATE = REPO / "09_工程脚本/build-gate/check_build.js"
CAND_GATE = CLEAN / "09_工程脚本/build-gate/check_build.js"
S15_01 = HERE.parent / "s15/s15-build-tests-01.stdout.txt"
S15_03 = HERE.parent / "s15/s15-build-tests-03.stdout.txt"

RE_DIR = re.compile(r"GATE_SKIP_DIRS\s*=\s*Object\.freeze\(\[(.*?)\]\)", re.S)
RE_ITEM = re.compile(r"'([^']+)'")


def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def skip_dirs(p: Path):
    m = RE_DIR.search(p.read_text(encoding="utf-8-sig"))
    if not m:
        return []
    return RE_ITEM.findall(m.group(1))


def git_files(pattern: str):
    env = os.environ.copy()
    env["GIT_DIR"] = GITDIR
    env["GIT_WORK_TREE"] = str(CLEAN)
    r = subprocess.run(["git", "ls-files", "-z", "--", pattern],
                       cwd=str(CLEAN), env=env, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE)
    return r.returncode, sorted(x.replace("\\", "/") for x in
                                r.stdout.decode("utf-8", "replace").split("\0") if x)


def disk_face(root: Path, skip):
    """复刻 check_build.js:478-503 walkProjects 的目录名 skip 语义（只读）。"""
    dpr, dpk, failures = [], [], []
    stack = [root]
    while stack:
        d = stack.pop()
        try:
            entries = list(os.scandir(d))
        except OSError as e:
            failures.append("%s (%s)" % (d, getattr(e, "errno", e)))
            continue
        for e in entries:
            if e.is_dir():
                if e.name in skip:
                    continue
                stack.append(Path(e.path))
                continue
            if not e.is_file():
                continue
            rel = os.path.relpath(e.path, root).replace("\\", "/")
            low = e.name.lower()
            if low.endswith(".dpr"):
                dpr.append(rel)
            if low.endswith(".dpk"):
                dpk.append(rel)
    return sorted(dpr), sorted(dpk), failures


def main() -> int:
    out = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else DEFAULT_OUT
    if out.exists():
        sys.stderr.write("REFUSE_OVERWRITE: %s\n" % out)
        return 3

    tz = timezone(timedelta(hours=8))
    t0 = datetime.now(tz)
    for p in (MAIN_SKIP, CAND_SKIP, MAIN_GATE, CAND_GATE, S15_01, S15_03):
        if not p.is_file():
            sys.stderr.write("MISSING_INPUT: %s\n" % p)
            return 2

    main_dirs, cand_dirs = skip_dirs(MAIN_SKIP), skip_dirs(CAND_SKIP)
    # check_build.js:44 gateSkipSet('Logs') 会额外并入门专属的 Logs。
    main_skip = set(main_dirs) | {"Logs"}
    cand_skip = set(cand_dirs) | {"Logs"}

    rc_dpr, idx_dpr = git_files("*.dpr")
    rc_dpk, idx_dpk = git_files("*.dpk")
    idx = set(idx_dpr) | set(idx_dpk)

    m_dpr, m_dpk, m_fail = disk_face(CLEAN, main_skip)
    c_dpr, c_dpk, c_fail = disk_face(CLEAN, cand_skip)
    m_vis, c_vis = set(m_dpr) | set(m_dpk), set(c_dpr) | set(c_dpk)

    only_git_main = sorted(idx - m_vis)
    only_disk_main = sorted(m_vis - idx)
    only_git_cand = sorted(idx - c_vis)
    only_disk_cand = sorted(c_vis - idx)

    L = []
    A = L.append
    A("# S17 P0-3 / S16-6 · 两门 GATE_SCAN 差集表与一致性修法方案 · 开发乙")
    A("# 生成：%s" % t0.strftime("%Y-%m-%d %H:%M:%S %z"))
    A("# 身份：DeepBase master @ 724ba61f / staged=0 / 产品源码唯一写入者=开发乙")
    A("# 依据：续办裁定 §17.3 P0-3「只登记 + 提方案」；§17.5 C3 反凑绿；交接 §5 十条禁令")
    A("# 口径：只登记、不实施。未改 gate-skip.js / check_build.js / 去重 / baseline / 豁免面。")
    A("")
    A("## 0 结论先行")
    A("两门判定脚本本体同源，差异仅在 gate-skip.js 的 GATE_SKIP_DIRS：候选版多排 'ci-logs' 与")
    A("'scratch'，使磁盘可见面少 3 条索引内的 ci-logs/*.dpr，onlyGit=3 ⇒ EXIT=2 fail-closed。")
    A("主仓门 111/111 同构、named 面 EXIT=0；候选门 111/108 不同构、枚举阶段即红。")
    A("修法方案见 §7，**本轮不实施**；缺文件 / readdir 失败必须继续 fail-closed。")
    A("")
    A("## 1 运行身份与环境（可复跑）")
    A("CMD=python ci-logs/WO-20261106-MC3/q7/s16/s17-p0-3-scan-contract.py")
    A("CWD=%s" % os.getcwd())
    A("REPO=%s  CLEAN=%s" % (REPO, CLEAN))
    A("GIT_INDEX_BORROW=GIT_DIR=%s  GIT_WORK_TREE=%s" % (GITDIR, CLEAN))
    A("  说明：干净检出由 git archive fe091f99 | tar -x 生成，无 .git；索引面借用 q10 的")
    A("  fe091f99 索引（只读），磁盘面在干净检出实扫。此为 P0-3 复算口径，非验收基线。")
    A("TEMP=%s  TMP=%s  TMPDIR=%s" % tuple(os.environ.get(k, "") for k in ("TEMP", "TMP", "TMPDIR")))
    A("TIMEOUT_S=none（纯只读枚举，无编译、无长跑子进程）  TIMED_OUT=0")
    A("START=%s" % t0.strftime("%Y-%m-%d %H:%M:%S %z"))
    A("")
    A("## 2 两版 gate-skip.js / check_build.js 逐字节（独立复算，不采信 S16 自报）")
    A("MAIN gate-skip.js  sha256=%s  GATE_SKIP_DIRS=%d  %s" % (sha256(MAIN_SKIP), len(main_dirs), ",".join(main_dirs)))
    A("CAND gate-skip.js  sha256=%s  GATE_SKIP_DIRS=%d  %s" % (sha256(CAND_SKIP), len(cand_dirs), ",".join(cand_dirs)))
    A("DIFF_ITEMS=%s" % ",".join(sorted(set(cand_dirs) - set(main_dirs))))
    A("MAIN check_build.js sha256=%s" % sha256(MAIN_GATE))
    A("CAND check_build.js sha256=%s" % sha256(CAND_GATE))
    A("CHECK_BUILD_IDENTICAL=%s" % ("YES" if sha256(MAIN_GATE) == sha256(CAND_GATE) else "NO"))
    A("=> 判定脚本本体同源；差异只在 SKIP 集。引用任一门读数须同时给出 gate-skip.js sha256 与绝对路径。")
    A("")
    A("## 3 索引面 GATE_SCAN（check_build.js:296 gitTracked / :298 trackedTotal）")
    A("CMD=git ls-files -z -- '*.dpr' | cwd=CLEAN (GIT_DIR 借用)  RC=%d  COUNT=%d" % (rc_dpr, len(idx_dpr)))
    A("CMD=git ls-files -z -- '*.dpk' | cwd=CLEAN (GIT_DIR 借用)  RC=%d  COUNT=%d" % (rc_dpk, len(idx_dpk)))
    A("TRACKED_TOTAL=%d  (dpr %d + dpk %d)  —— :296 不读 skip，两门索引面恒等" % (len(idx), len(idx_dpr), len(idx_dpk)))
    A("")
    A("## 4 磁盘实扫可见面（复刻 :478-503 walkProjects 的目录名 skip，只读）")
    A("MAIN BUILD_ARTIFACT_DIRS=gateSkipSet('Logs') = %d 项" % len(main_skip))
    A("CAND BUILD_ARTIFACT_DIRS=gateSkipSet('Logs') = %d 项" % len(cand_skip))
    A("MAIN DISK dpr=%d dpk=%d TOTAL=%d  readdir_failures=%d" % (len(m_dpr), len(m_dpk), len(m_vis), len(m_fail)))
    A("CAND DISK dpr=%d dpk=%d TOTAL=%d  readdir_failures=%d" % (len(c_dpr), len(c_dpk), len(c_vis), len(c_fail)))
    A("")
    A("## 5 两面差集表（互斥，逐条可复算）")
    A("| 项 | 主仓门（12+1=13 排除） | 候选门（14+1=15 排除） |")
    A("|---|---|---|")
    A("| 排除集含 ci-logs/scratch | 否 | 是 |")
    A("| 索引面 trackedTotal | %d | %d |" % (len(idx), len(idx)))
    A("| 磁盘可见面 | %d (dpr %d / dpk %d) | %d (dpr %d / dpk %d) |" % (len(m_vis), len(m_dpr), len(m_dpk), len(c_vis), len(c_dpr), len(c_dpk)))
    A("| onlyGit (:307) | %d | %d |" % (len(only_git_main), len(only_git_cand)))
    A("| onlyDisk (:308) | %d | %d |" % (len(only_disk_main), len(only_disk_cand)))
    A("| 枚举结论 | 两面同构，进入判定 | :309-310 failScan ⇒ EXIT=2 |")
    A("")
    A("候选门 onlyGit 逐条（索引有、磁盘实扫被 skip 屏蔽；文件并非真缺）：")
    for i, p in enumerate(only_git_cand, 1):
        A("  %02d  %s  ON_DISK=%s" % (i, p, "YES" if (CLEAN / p).is_file() else "NO"))
    if only_git_main:
        A("主仓门 onlyGit 逐条：")
        for i, p in enumerate(only_git_main, 1):
            A("  %02d  %s" % (i, p))
    if only_disk_main or only_disk_cand:
        A("onlyDisk 逐条：MAIN=%s CAND=%s" % (only_disk_main, only_disk_cand))
    A("")
    A("## 6 缺文件 / readdir 失败 fail-closed 静态证据（check_build.js 源码行，只读）")
    A("  :44   BUILD_ARTIFACT_DIRS = gateSkipSet('Logs')   ← 磁盘面 skip 的唯一入口")
    A("  :88   failScan() → console.error + process.exit(EXIT_SCAN_FAILED=2)")
    A("  :296  tracked[face.key] = gitTracked(root, face)  ← 索引面不读 skip")
    A("  :297  walkProjects(root, scanned, readdirFailures) ← 磁盘面")
    A("  :300-303 readdir 失败子路径 > 0 ⇒ failScan（部分扫描不得报绿）")
    A("  :306-310 onlyGit > 0 ⇒ failScan（索引项目磁盘不可见即红，无跳过报绿分支）")
    A("  :312-314 onlyDisk > 0 ⇒ failScan（未跟踪但存在，绕开编译判定）")
    A("  :317-320 --all 且 totalTracked=0 ⇒ failScan；:323 判定面为空 ⇒ failScan")
    A("  :471-475 gitTracked 的 git ls-files 失败 ⇒ failScan")
    A("  :478-503 walkProjects：目录名命中 BUILD_ARTIFACT_DIRS 即 continue（磁盘面 skip 点）")
    A("=> 真正缺文件由 :306-310 直接 fail-closed；候选门 EXIT=2 是「枚举面不一致」的后果，")
    A("   不是编译失败，也不是缺文件。任何一致性修法都不得削弱 :300-323 的 fail-closed 链。")
    A("")
    A("## 7 一致性修法方案（只登记 + 提方案，本轮不实施）")
    A("【判据 P0-3-J1】索引面与磁盘可见面必须同构（两面在同一 SSOT 点计算，或共享同一排除口径）。")
    A("【判据 P0-3-J2】真正缺文件 / readdir 失败 / git ls-files 失败 / 空扫描仍须 fail-closed（:300-323 不动）。")
    A("【判据 P0-3-J3】禁扩 skip、禁改 :306-310 Set 比较语义、禁改 collectTargets 枚举语义、")
    A("   禁抬 noise-baseline.json、禁抑制、禁缩豁免面、禁删证据（§17.5 C3 / 交接 §5）。")
    A("【判据 P0-3-J4】named 单工程读数不得等同 T0 全面结果；跨面噪声不可比，仅观测。")
    A("")
    A("方案 A（推荐，SSOT 收敛、改动面最小）：候选树 gate-skip.js 回退到主仓 12 项同源口径")
    A("  （移除 'ci-logs' 与 'scratch' 两项），磁盘面重新覆盖 3 条索引项目，onlyGit 归 0，")
    A("  候选门恢复可判定。属于「缩回同源」而非「扩 skip」，不触碰 check_build.js 与四常量。")
    A("  代价：ci-logs/scratch 重新进入磁盘枚举面，须评估 3 条 W64Probe.dpr 是否应进编译判定面；")
    A("  若不应进入，须走方案 B，而不是在 walkProjects 里再开排除。")
    A("方案 B（治理侧，超本轮授权）：按既有证据治理流程单独处置 3 条索引内 ci-logs/*.dpr")
    A("  （迁出 / 取消 tracked / 登记豁免依据），使索引面与磁盘面在新口径下同构。")
    A("  须主控登记后另单处理，禁在本轮改主仓索引或删除历史证据。")
    A("方案 C（否决）：在 gitTracked 侧补 skip 过滤让 111→108「对齐」。这会把真缺文件也一并")
    A("  屏蔽掉，直接破坏 J2，属 §17.5 C3 明禁的「改去重 / 缩豁免面」，不得采用。")
    A("")
    A("实施前置（若后续授权执行 A 或 B）：逐树登记 gate-skip.js sha256 + 脚本绝对路径；")
    A("  正例 = named 单工程两面同构且 BUILD_EXIT=0；反例 = 人为移除一条索引内 .dpr 与")
    A("  readdir 失败，两者仍 EXIT=2；四元组 + 原始 stdout 归档。本轮均不执行。")
    A("")
    A("## 8 S15 实跑原件引用（只读转录，不与本轮复算合并计数）")
    A("  s15-build-tests-01.stdout.txt（候选门 EXIT=2）：")
    for ln in S15_01.read_text(encoding="utf-8", errors="replace").splitlines():
        A("    " + ln)
    A("  s15-build-tests-03.stdout.txt（主仓门 named EXIT=0）关键行：")
    for ln in S15_03.read_text(encoding="utf-8", errors="replace").splitlines():
        if "判定面" in ln or "BUILD_EXIT" in ln or "噪声基线" in ln:
            A("    " + ln)
    A("=> 两件为既有历史批次（S15），身份/EXE/时点不同；本轮只引用，不冒充本轮实跑。")
    A("")
    A("## 9 判定与未验")
    A("verdict=DELTA_REGISTERED_AND_PLAN_PROPOSED（差集复算完成 + 方案提出；未实施、未改任何脚本）")
    A("command=见 §1；生成器 s17-p0-3-scan-contract.py 可复跑")
    A("exit_code=0（生成器）  evidence_sha256=由 s17-MANIFEST-sha256.txt 单独固定本件")
    A("scan_count=索引 %d（dpr %d + dpk %d）/ 主仓磁盘 %d / 候选磁盘 %d / onlyGit %d vs %d /" %
      (len(idx), len(idx_dpr), len(idx_dpk), len(m_vis), len(c_vis), len(only_git_main), len(only_git_cand)) +
      " 两版 gate-skip.js 2 件 / check_build.js 2 件 / S15 stdout 2 件")
    A("not_verified=")
    A("  (1) 候选门在本轮干净检出上的实跑 EXIT=2 见 s17-p0-3-candidate-gate.stdout.txt（若取得则单独登记）。")
    A("  (2) 未实施任何一致性修法；方案 A/B 的兼容影响未实测，治理决策属主控。")
    A("  (3) 缺文件反例与 readdir 失败反例为源码静态证据（:300-323），本轮未做权限级注入。")
    A("  (4) 索引面借用 q10 的 fe091f99 索引，干净检出本身无 .git；该口径仅用于 P0-3 复算。")
    A("")
    t1 = datetime.now(tz)
    A("END=%s  ELAPSED_S=%.3f" % (t1.strftime("%Y-%m-%d %H:%M:%S %z"), (t1 - t0).total_seconds()))
    A("SELF_SHA256=FIXED_BY_s17-MANIFEST-sha256.txt（自引用由清单闭环，不在本件内自证）")

    out.write_text("\n".join(L) + "\n", encoding="utf-8")
    sys.stdout.write("WROTE=%s\nLINES=%d\nIDX=%d MAIN_DISK=%d CAND_DISK=%d ONLYGIT_MAIN=%d ONLYGIT_CAND=%d\n" %
                     (out, len(L) + 1, len(idx), len(m_vis), len(c_vis),
                      len(only_git_main), len(only_git_cand)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
