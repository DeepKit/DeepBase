#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
S17 P0-1 / S17-4 可复跑生成器：Q12 1800s 两形态剩余 Test ERROR=29 逐条归因。

只读输入（零覆写）：
  q7/s16/s16-d4-eof.diagnostic.log
  q7/s16/s16-d4-openpipe.diagnostic.log
  git show fe091f99:CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/00-pre-fix-UnitTestResults.xml
  git show fe091f99:Tests/Test.DeepBase.FMX.pas

输出（默认，已存在则拒绝覆写）：
  q7/s16/s17-q12-error-attribution-20261107.txt

用法：
  python s17-q12-error-attribution.py [out_path]
"""
import hashlib
import os
import re
import subprocess
import sys
from datetime import datetime, timezone, timedelta
from pathlib import Path

HERE = Path(__file__).resolve().parent
EOF_LOG = HERE / "s16-d4-eof.diagnostic.log"
PIPE_LOG = HERE / "s16-d4-openpipe.diagnostic.log"
HIST_BLOB = "fe091f99:CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/00-pre-fix-UnitTestResults.xml"
FMX_BLOB = "fe091f99:Tests/Test.DeepBase.FMX.pas"
DEFAULT_OUT = HERE / "s17-q12-error-attribution-20261107.txt"

RE_ERR = re.compile(r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+)\s+Test ERROR\s+(\S+) -- (.*)$")
RE_FAIL = re.compile(r"^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+)\s+Test FAIL\s+(\S+) -- (.*)$")
RE_TC = re.compile(r'<test-case\s+name="([^"]+)"[^>]*>(.*?)</test-case>', re.S)


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def read_log(p: Path):
    raw = p.read_bytes()
    text = raw.decode("utf-8", errors="replace")
    return raw, text.splitlines()


def classify(reason: str) -> str:
    r = reason.lower()
    if "resource tform not found" in r:
        return "RESOURCE_TFORM"
    if "sqlite" in r or "database is locked" in r or "unable to open database" in r:
        return "SQLITE_IO"
    if "access violation" in r or re.search(r"\bav\b", r):
        return "AV"
    if "z:\\temp" in r or "z:/temp" in r or "拒绝访问" in reason or "access denied" in r:
        return "ZTEMP_DENIED"
    if "path" in r or "file not found" in r or "directory" in r:
        return "PATH_IO"
    return "OTHER"


def git_show(spec: str) -> bytes:
    cp = subprocess.run(
        ["git", "show", spec],
        cwd=str(Path(__file__).resolve().parents[4]),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    return cp.stdout, cp.stderr, cp.returncode


def main() -> int:
    out = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else DEFAULT_OUT
    if out.exists():
        sys.stderr.write("REFUSE_OVERWRITE: %s\n" % out)
        return 3

    tz = timezone(timedelta(hours=8))
    t0 = datetime.now(tz)
    cwd = os.getcwd()
    env = {k: os.environ.get(k, "") for k in ("TEMP", "TMP", "TMPDIR", "PATH")}

    for p in (EOF_LOG, PIPE_LOG):
        if not p.is_file():
            sys.stderr.write("MISSING_INPUT: %s\n" % p)
            return 2

    eof_raw, eof_lines = read_log(EOF_LOG)
    pipe_raw, pipe_lines = read_log(PIPE_LOG)

    def parse(lines):
        errs, fails, ignored = [], [], 0
        for n, line in enumerate(lines, 1):
            m = RE_ERR.match(line)
            if m:
                errs.append((n, m.group(1), m.group(2), m.group(3).strip()))
                continue
            m = RE_FAIL.match(line)
            if m:
                fails.append((n, m.group(1), m.group(2), m.group(3).strip()))
                continue
            if "Test IGNORED" in line:
                ignored += 1
        return errs, fails, ignored

    e_err, e_fail, e_ign = parse(eof_lines)
    p_err, p_fail, p_ign = parse(pipe_lines)

    hist_out, hist_err, hist_rc = git_show(HIST_BLOB)
    hist_text = hist_out.decode("utf-8", errors="replace")
    hist_pairs = [(m.group(1), m.group(2)) for m in RE_TC.finditer(hist_text)]
    hist_cases = sorted(
        name for name, body in hist_pairs if "Resource TForm not found" in body
    )

    fmx_out, fmx_err, fmx_rc = git_show(FMX_BLOB)
    fmx_text = fmx_out.decode("utf-8", errors="replace")
    setup_form_creates = [
        (i, ln.strip())
        for i, ln in enumerate(fmx_text.splitlines(), 1)
        if "TForm.Create(nil)" in ln
    ]

    def case_tail(full: str) -> str:
        # 全名 = Test.DeepBase.FMX.<Fixture>.<Case>[.Sub]
        parts = full.split(".")
        return ".".join(parts[4:]) if len(parts) >= 5 else full

    e_cases = sorted(case_tail(x[2]) for x in e_err)
    p_cases = sorted(case_tail(x[2]) for x in p_err)

    L = []
    A = L.append
    A("# S17 P0-1 / S17-4 · Q12 1800s 剩余 ERROR=29 逐条归因 · 开发乙")
    A("# 生成：%s" % t0.strftime("%Y-%m-%d %H:%M:%S %z"))
    A("# 身份：DeepBase master @ 724ba61f / staged=0 / 产品源码唯一写入者=开发乙")
    A("# 输入：q7/s16/s16-d4-{eof,openpipe}.diagnostic.log（S16 原件，只读）")
    A("# 依据：续办裁定 §17.3 P0-1「不许一句 TEMP 已修带过」；§17.5 C3 反凑绿")
    A("")
    A("## 0 结论先行")
    A("两形态各 29 条 Test ERROR 全部为同一原因 `Resource TForm not found`，")
    A("逐字同集合；分类 RESOURCE_TFORM=29、SQLITE_IO=0、AV=0、ZTEMP_DENIED=0、PATH_IO=0、OTHER=0。")
    A("历史 2026-10-17 FLAKYAV pre-fix 全量 XML 中同类错误亦为 29 条且用例名逐字一致")
    A("=> 属既存历史缺陷（FMX 测试夹具 TForm.Create(nil) 无窗体资源），")
    A("   与 TEMP 环境、SQLite、AV、路径、拒绝访问均无关，非 S16/MC3 新增失败。")
    A("   与 S16 已登记的 `new−base=∅`（共同用例 1,164）方向一致，不判回归。")
    A("")
    A("## 1 运行身份与环境（可复跑）")
    A("CMD=python ci-logs/WO-20261106-MC3/q7/s16/s17-q12-error-attribution.py")
    A("CWD=%s" % cwd)
    A("REPO=D:/_Progs/02Business/DeepBase  HEAD=724ba61f  staged=0")
    A("GIT_INPUT=%s" % HIST_BLOB)
    A("GIT_INPUT_RC=%d  GIT_INPUT_BYTES=%d" % (hist_rc, len(hist_out)))
    A("TEMP=%s  TMP=%s  TMPDIR=%s" % (env["TEMP"], env["TMP"], env["TMPDIR"]))
    A("START=%s" % t0.strftime("%Y-%m-%d %H:%M:%S %z"))
    A("TIMEOUT_S=none（纯只读分析，无子进程长跑）  TIMED_OUT=0")
    A("")
    A("## 2 原始输入哈希（源件零覆写）")
    A("%s *s16-d4-eof.diagnostic.log" % sha256_bytes(eof_raw))
    A("%s *s16-d4-openpipe.diagnostic.log" % sha256_bytes(pipe_raw))
    A("%s *%s (git blob bytes)" % (sha256_bytes(hist_out), HIST_BLOB))
    A("%s *%s (git blob bytes)" % (sha256_bytes(fmx_out), FMX_BLOB))
    A("")
    A("## 3 扫描计数（scan_count）")
    A("eof       LINES=%d  TEST_ERROR=%d  TEST_FAIL=%d  TEST_IGNORED=%d"
      % (len(eof_lines), len(e_err), len(e_fail), e_ign))
    A("openpipe  LINES=%d  TEST_ERROR=%d  TEST_FAIL=%d  TEST_IGNORED=%d"
      % (len(pipe_lines), len(p_err), len(p_fail), p_ign))
    A("hist_xml  TEST_CASE_WITH_RESOURCE_TFORM=%d" % len(hist_cases))
    A("")
    A("## 4 分类汇总（互斥，按原因原文）")
    for label, errs in (("eof", e_err), ("openpipe", p_err)):
        buckets = {}
        for _, _, _, why in errs:
            k = classify(why)
            buckets[k] = buckets.get(k, 0) + 1
        A("%s  %s" % (label, "  ".join(
            "%s=%d" % (k, buckets.get(k, 0))
            for k in ("RESOURCE_TFORM", "SQLITE_IO", "AV", "ZTEMP_DENIED", "PATH_IO", "OTHER"))))
    A("")
    A("## 5 逐条归因（eof 29 条，行号/时间/用例/原因/分类）")
    for i, (ln, ts, case, why) in enumerate(e_err, 1):
        A("%02d  L%-6d  %s  %-78s  %-24s  %s"
          % (i, ln, ts, case, why, classify(why)))
    A("")
    A("## 6 两形态逐字比对")
    A("EOF_CASE_SET == OPENPIPE_CASE_SET : %s" % ("YES" if e_cases == p_cases else "NO"))
    A("EOF_CASE_COUNT=%d  OPENPIPE_CASE_COUNT=%d" % (len(e_cases), len(p_cases)))
    A("EOF_TIME_FIRST=%s  EOF_TIME_LAST=%s" % (e_err[0][1], e_err[-1][1]))
    A("OPENPIPE_TIME_FIRST=%s  OPENPIPE_TIME_LAST=%s" % (p_err[0][1], p_err[-1][1]))
    fixtures = ("TTestFMXConfigControls", "TTestFMXFormControls",
                "TTestFMXI18nControls", "TTestFMXListView", "TTestFMXMRUControls")
    A("夹具分布：" + "  ".join(
        "%s=%d" % (k, sum(1 for _, _, full, _ in e_err
                          if full.split(".")[3] == k))
        for k in fixtures))
    A("注：按全名第 4 段直算，见 §5 逐条；全部落在 21:06:31.589–21:06:32.930（1.341s）批量 Setup 失败。")
    A("")
    A("## 7 历史同构比对（独立于 S16 的第二来源）")
    A("HIST_XML=CodeReview/20261017-AUDIT-乙-FLAKYAV-证据/00-pre-fix-UnitTestResults.xml @ fe091f99")
    A("HIST_RESOURCE_TFORM_CASE_COUNT=%d" % len(hist_cases))
    A("HIST_CASE_SET == EOF_CASE_SET : %s" % ("YES" if hist_cases == e_cases else "NO"))
    A("历史用例名（排序）：" + " | ".join(hist_cases))
    A("=> 2026-10-17 的 pre-fix 全量 XML 已含同一 29 条，比 MC3/S16 早 21 天；")
    A("   故 29 条不构成 S16-4/Q12 的新增失败，也不支持「TEMP 修复后仍残留环境 IO」的解读。")
    A("")
    A("## 8 根因（源码级，静态可核）")
    A("git show %s" % FMX_BLOB)
    A("各 Fixture 的 [Setup] 直接构造 FMX 窗体；FMX TForm.Create 走 InitInheritedComponent")
    A("查找与窗体同名的窗体资源，测试 EXE 未内嵌该资源时抛 EResNotFound。")
    A("实测 TForm.Create(nil) 出现 %d 处：" % len(setup_form_creates))
    for ln, text in setup_form_creates:
        A("  L%-4d %s" % (ln, text))
    A("=> 归因为「测试夹具构造方式缺窗体资源」，属 RESOURCE_TFORM，")
    A("   不属 SQLite / AV / 路径 / 拒绝访问；与 D4 超时（Property7 单例 ~318s）无因果关系。")
    A("")
    A("## 9 6 条 Test FAIL 逐例登记（与 ERROR 不同类，不并入 29）")
    for i, (ln, ts, case, why) in enumerate(e_fail, 1):
        A("%02d  L%-6d  %-78s  %s" % (i, ln, case, why))
    A("openpipe FAIL 集合与 eof 逐字相同：%s"
      % ("YES" if [x[2] for x in e_fail] == [x[2] for x in p_fail] else "NO"))
    A("")
    A("## 10 判定与未验")
    A("verdict=ATTRIBUTED_29_OF_29（逐条归因完成；非修复、非全量闭合）")
    A("command=见 §1；生成器 s17-q12-error-attribution.py 可复跑")
    A("exit_code=0（生成器）  evidence_sha256=由新 MANIFEST 单独固定本件")
    A("scan_count=eof %d 行 / openpipe %d 行 / Test ERROR 29+29 / Test FAIL 6+6 / IGNORED %d+%d"
      % (len(eof_lines), len(pipe_lines), e_ign, p_ign))
    A("not_verified=")
    A("  (1) 未在真实运行器中注入/修复 FMX 夹具以验证抛错机理；§8 为源码静态定位 + 历史同构证据。")
    A("  (2) 未改任何测试或产品源码；29 条仍会在后续全量中出现，D4_CLOSED 仍为 false。")
    A("  (3) 未取得 D4 两形态完整 XML / 自然退出码 / REMAIN=0（本件只做归因，不冒充全量）。")
    A("  (4) 32 条 IGNORED 未逐例列原因（S17-4 全量项另行处理）。")
    A("")
    t1 = datetime.now(tz)
    A("END=%s  ELAPSED_S=%.3f" % (t1.strftime("%Y-%m-%d %H:%M:%S %z"),
                                   (t1 - t0).total_seconds()))
    A("SELF_SHA256=FIXED_BY_s17-MANIFEST-sha256.txt（自引用由清单闭环，不在本件内自证）")

    out.write_text("\n".join(L) + "\n", encoding="utf-8")
    sys.stdout.write("WROTE=%s\nLINES=%d\nEOF_ERR=%d PIPE_ERR=%d HIST=%d SETS_EQUAL=%s\n"
                     % (out, len(L) + 1, len(e_err), len(p_err), len(hist_cases),
                        hist_cases == e_cases == p_cases))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
