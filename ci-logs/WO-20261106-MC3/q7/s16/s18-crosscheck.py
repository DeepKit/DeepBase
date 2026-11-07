#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
S18 补遗A · 独立交叉复核器（只读 + 临时目录回放，不写仓库任何既有文件）

用途：
  1) 独立复算两通道 E2 双清单（工作树字节 / committed blob 字节）；
  2) 从 .b64 恢复件解码，逐成员与来源清单比对，验证「可从版本控制还原工作树字节」；
  3) 独立精算 4hex 三口径概率；
  4) 独立复算 E5 两版扫描契约 sha、四常量、43 件集合与守恒读数。
输出：纯 stdout（由调用方重定向归档为 s18-crosscheck-raw.stdout.txt）；退出码 0 表示
       「复算执行完成」，不等于任何功能/准出结论。

约束：不修改任何既有 MANIFEST*、D7 在制品、产品源码、四常量、门禁脚本；
      不调用 git add / commit / checkout / reset。
"""
import base64
import gzip
import hashlib
import io
import os
import re
import subprocess
import sys
import tarfile
from decimal import Decimal, getcontext
from pathlib import Path

getcontext().prec = 40
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]          # s16 -> q7 -> WO-... -> ci-logs -> repo
Q7S14 = HERE.parent / "s14"


def sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def readb(p: Path) -> bytes:
    return p.read_bytes()


def git(*args: str) -> bytes:
    return subprocess.run(["git", "-C", str(REPO), *args],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          check=False).stdout


def parse_manifest(p: Path):
    out = []
    for ln in p.read_text(encoding="utf-8", errors="replace").splitlines():
        ln = ln.strip()
        if not ln or ln.startswith("#"):
            continue
        m = re.match(r"^([0-9a-f]{64})\s+\*(.+)$", ln)
        if m:
            out.append((m.group(1), m.group(2).strip()))
    return out


def norm(s: str) -> str:
    s = s.replace("\\", "/")
    while s.startswith("./"):
        s = s[2:]
    while s.startswith("../"):
        s = s[3:]
    return s.lstrip("/")


def rel_to_repo(member: str) -> str:
    """清单里 ./name 相对 q7/s16；../s14/name 相对 q7/s14。"""
    if member.startswith("./"):
        return "ci-logs/WO-20261106-MC3/q7/s16/" + member[2:]
    if member.startswith("../s14/"):
        return "ci-logs/WO-20261106-MC3/q7/s14/" + member[len("../s14/"):]
    if member.startswith("../"):
        return "ci-logs/WO-20261106-MC3/q7/" + member[3:]
    return "ci-logs/WO-20261106-MC3/q7/s16/" + member


def section(t: str):
    print("\n=== %s ===" % t)


def verify_worktree(name: str):
    section("WORKTREE MANIFEST " + name)
    entries = parse_manifest(HERE / name)
    ok = bad = missing = 0
    for h, member in entries:
        p = REPO / rel_to_repo(member)
        if not p.exists():
            missing += 1
            print("MISSING " + member)
            continue
        got = sha(readb(p))
        if got == h:
            ok += 1
        else:
            bad += 1
            print("MISMATCH %s declared=%s measured=%s" % (member, h, got))
    print("MANIFEST=%s ENTRIES=%d OK=%d FAIL=%d MISSING=%d" %
          (name, len(entries), ok, bad, missing))
    return (len(entries), ok, bad, missing)


def verify_blob(name: str, head: str):
    section("BLOB MANIFEST " + name)
    entries = parse_manifest(HERE / name)
    ok = bad = missing = 0
    for h, member in entries:
        rp = rel_to_repo(member)
        blob = git("show", "%s:%s" % (head, rp))
        if not blob:
            missing += 1
            print("BLOB_MISSING " + rp)
            continue
        got = sha(blob)
        if got == h:
            ok += 1
        else:
            bad += 1
            print("BLOB_MISMATCH %s declared=%s measured=%s" % (rp, h, got))
    print("MANIFEST=%s ANCHOR=%s ENTRIES=%d OK=%d FAIL=%d MISSING=%d" %
          (name, head, len(entries), ok, bad, missing))
    return (len(entries), ok, bad, missing)


def decode_b64(name: str):
    raw = (HERE / name).read_bytes()
    cr = raw.count(b"\r")
    nonascii = sum(1 for x in raw if x > 127)
    b64 = b"".join(raw.split())
    tgz = base64.b64decode(b64, validate=True)
    print("B64_FILE=%s BYTES=%d CR=%d NON_ASCII=%d B64_SHA=%s TGZ_BYTES=%d TGZ_SHA=%s" %
          (name, len(raw), cr, nonascii, sha(raw), len(tgz), sha(tgz)))
    return tgz


def replay(tgz: bytes, label: str, expected: dict, check_names=None):
    section("REPLAY " + label)
    tf = tarfile.open(fileobj=io.BytesIO(tgz), mode="r:gz")
    members = [m for m in tf.getmembers() if m.isfile()]
    ok = bad = absent = 0
    seen = set()
    for m in members:
        key = norm(m.name)
        seen.add(key)
        data = tf.extractfile(m).read()
        exp = expected.get(key)
        if exp is None:
            absent += 1
            print("NO_EXPECTED " + m.name)
            continue
        got = sha(data)
        if got == exp:
            ok += 1
        else:
            bad += 1
            print("BYTE_MISMATCH %s expected=%s measured=%s" % (m.name, exp, got))
    print("REPLAY=%s MEMBERS=%d EXPECTED=%d OK=%d FAIL=%d NO_EXPECTED=%d" %
          (label, len(members), len(expected), ok, bad, absent))
    if check_names is not None:
        miss = sorted(set(expected) - seen)
        print("EXPECTED_NOT_IN_TAR=%d %s" % (len(miss), ",".join(miss[:5])))
    tf.close()
    return (len(members), ok, bad, absent)


def main():
    print("S18_CROSSCHECK=independent_readonly_recompute")
    print("REPO=%s" % REPO)
    print("HEAD=%s" % git("rev-parse", "HEAD").decode().strip())
    print("STAGED=%d" % len(git("diff", "--cached", "--name-only").decode().splitlines()))
    print("CORE_AUTOCRLF=%s" % git("config", "--get", "core.autocrlf").decode().strip())

    # ---- 1 双清单独立复算（两通道各 A/B）----
    results = {}
    for f in ("MANIFEST-s18-worktree-sha256.txt", "MANIFEST-s18-d7-worktree-sha256.txt"):
        results[f] = verify_worktree(f)
    head = git("rev-parse", "--short", "HEAD").decode().strip()
    for f in ("MANIFEST-s18-blob-sha256.txt", "MANIFEST-s18-d7-blob-sha256.txt"):
        results[f] = verify_blob(f, head)

    # ---- 2 恢复件逐字节回放 ----
    p0 = decode_b64("s18-d7-p0-recovery.tar.gz.b64.txt")
    q9 = decode_b64("s18-d7-q9-recovery.tar.gz.b64.txt")
    add_b64 = git("show", "6e86ebf2:ci-logs/WO-20261106-MC3/q7/s16/s17-addendum-recovery.tar.gz.b64.txt")
    print("ADDENDUM_BLOB_B64_BYTES=%d B64_SHA=%s" % (len(add_b64), sha(add_b64)))
    add_tgz = base64.b64decode(b"".join(add_b64.split()), validate=True)

    exp_p0 = {norm(m): h for h, m in parse_manifest(HERE / "MANIFEST-s17-sha256.txt")}
    exp_add = {norm(m): h for h, m in parse_manifest(HERE / "MANIFEST-s17-addendum-sha256.txt")}
    exp_q9 = {}
    for ln in (HERE / "s18-d7-q9-78-rehash.txt").read_text(encoding="utf-8", errors="replace").splitlines():
        parts = [x.strip() for x in ln.split("|")]
        if len(parts) >= 5 and parts[0].isdigit():
            exp_q9[norm(parts[1])] = parts[2]
    print("EXPECTED_COUNTS P0=%d ADDENDUM=%d Q9=%d" %
          (len(exp_p0), len(exp_add), len(exp_q9)))
    r_p0 = replay(p0, "P0_15", exp_p0)
    r_add = replay(add_tgz, "ADDENDUM_15_FROM_COMMITTED_BLOB", exp_add)
    r_q9 = replay(q9, "Q9_78", exp_q9)

    # ---- 3 4hex 三口径独立精算 ----
    section("4HEX PROBABILITY RECOMPUTE (Decimal, prec=40)")
    space = Decimal(2) ** 16
    single = Decimal(1) / space
    batch = Decimal(1) - (Decimal(1) - single) ** 9
    lin = Decimal(9) / space
    print("SPACE=2^16=%s" % space)
    print("SINGLE=1/65536=%s" % single)
    print("BATCH9=1-(1-1/65536)^9=%s" % batch)
    print("LINEAR_UPPER=9/65536=%s" % lin)
    print("OVERESTIMATE=9/65536-BATCH9=%s" % (lin - batch))
    print("EXHAUST_ONE_PAYLOAD=65536 EXPECTED_POSITION=65536/2=%s" % (space / 2))
    print("EXHAUST_9_PAYLOADS=9*65536=%s" % (9 * space))
    print("K3_LINEAR=3/65536=%s" % (Decimal(3) / space))

    # ---- 4 E5 两版扫描契约 + 四常量 ----
    section("E5 SCAN CONTRACT SHAS")
    paths = {
        "MAIN": REPO / "09_工程脚本/gate-skip.js",
        "CAND_S16": Path("D:/_MC3_S16_clean/fe091f99_s17/09_工程脚本/gate-skip.js"),
        "CAND_S17": Path("D:/_MC3_S17_clean/fe091f99_s17/09_工程脚本/gate-skip.js"),
        "CHECK_BUILD": REPO / "09_工程脚本/build-gate/check_build.js",
    }
    for k, p in paths.items():
        print("%s SHA=%s EXISTS=%s PATH=%s" %
              (k, sha(readb(p)) if p.exists() else "MISSING", p.exists(), p))
    section("FOUR CONSTANTS")
    for rel in ("09_工程脚本/build-gate/noise-baseline.json",
                "09_工程脚本/encoding-gate/pas_encoding_baseline.json",
                ".gitignore", "AGENTS.md"):
        p = REPO / rel
        print("%s *%s" % (sha(readb(p)) if p.exists() else "MISSING", rel))
    set43 = git("diff", "--name-only").decode().strip().splitlines()
    set43_sorted = "\n".join(sorted(set43)) + ("\n" if set43 else "")
    print("SET43_COUNT=%d SET43_HASH=%s" %
          (len(set43), hashlib.sha256(set43_sorted.encode()).hexdigest()))
    print("WORKTREES=%d" % len([x for x in git("worktree", "list").decode().splitlines()
                                if x.strip()]))

    # ---- 5 D7 在制品快照（只读，防实时改写）----
    section("D7 IN-PROGRESS SNAPSHOT (read-only, volatile)")
    d7 = sorted(HERE.glob("s18-d7-*")) + sorted(HERE.glob("MANIFEST-s18-d7-*"))
    for p in d7:
        b = readb(p)
        print("SNAP %s BYTES=%d SHA=%s CR=%d" % (p.name, len(b), sha(b), b.count(b"\r")))
    print("D7_SNAPSHOT_COUNT=%d" % len(d7))

    # ---- 6 汇总 ----
    section("SUMMARY")
    print("WORKTREE_MANIFESTS=%s" % ";".join("%s:%d/%d" % (k, v[1], v[0])
                                            for k, v in results.items() if "worktree" in k))
    print("BLOB_MANIFESTS=%s" % ";".join("%s:%d/%d" % (k, v[1], v[0])
                                        for k, v in results.items() if "blob" in k))
    print("REPLAYS P0=%d/%d ADDENDUM=%d/%d Q9=%d/%d" %
          (r_p0[1], r_p0[0], r_add[1], r_add[0], r_q9[1], r_q9[0]))
    print("CROSSCHECK_EXIT=0")
    return 0


if __name__ == "__main__":
    sys.exit(main())
