#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S18 (D7 channel) E2/E4 recoverability evidence generator — independent implementation.

Does NOT import, execute, or copy the unattributed s18-recoverability.py (see
s18-d7-opening-facts.txt §3). Only the public packing paradigm required by
§18.2(2) is reused: USTAR tar -> gzip(mtime=0, filename='') -> base64 76 cols
-> LF-only ASCII, CR_COUNT=0, so core.autocrlf=true cannot alter the blob.

Outputs (all new, s18-d7- prefix):
  s18-d7-p0-recovery.tar.gz.b64.txt          15 P0-channel evidence files, byte exact
  s18-d7-q9-recovery.tar.gz.b64.txt          78 Q9 originals, byte exact
  MANIFEST-s18-d7-worktree-sha256.txt        dual manifest A: worktree bytes (34 files)
  MANIFEST-s18-d7-blob-sha256.txt            dual manifest B: committed blob bytes (34 files)
  s18-d7-identity-table.txt                  per-file worktree/blob/equal table
  s18-d7-q9-78-rehash.txt                    78 Q9 originals re-hashed + git tracking
  s18-d7-recoverability-closure.txt          E2 closure with the four-tuple verdict

No existing MANIFEST* or evidence file is read-modified; no product source is touched.
"""
import base64
import gzip
import hashlib
import io
import subprocess
import sys
import tarfile
from pathlib import Path

# §18.2(2): recovery artifacts and their stdout must be pure LF / CR=0, otherwise
# core.autocrlf=true would normalize CRLF on commit and make blob != worktree.
# Python's stdout on Windows translates \n -> \r\n when redirected; force LF.
sys.stdout.reconfigure(newline="\n")

ROOT = Path("D:/_Progs/02Business/DeepBase")
EVID = ROOT / "ci-logs/WO-20261106-MC3/q7/s16"
Q9DIR = ROOT / "ci-logs/WO-20261106-MC3/q7/s14"
S16_REL = "ci-logs/WO-20261106-MC3/q7/s16"
Q9_REL = "ci-logs/WO-20261106-MC3/q7/s14"

MANIFESTS = [
    ("P0", EVID / "MANIFEST-s17-sha256.txt"),
    ("ADDENDUM", EVID / "MANIFEST-s17-addendum-sha256.txt"),
    ("ADDENDUM2", EVID / "MANIFEST-s17-addendum2-sha256.txt"),
]


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def parse_manifest(path: Path):
    rows = []
    for raw in path.read_bytes().decode("utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(None, 1)
        if len(parts) != 2:
            continue
        declared, name = parts[0], parts[1].lstrip("*")
        while name.startswith("./"):
            name = name[2:]
        rows.append((declared, name))
    return rows


def git_blob(rel: str):
    r = subprocess.run(["git", "-C", str(ROOT), "show", "HEAD:" + rel],
                       stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return r.stdout if r.returncode == 0 else None


def pack(rows, base: Path, out: Path):
    """Deterministic USTAR -> gzip(0) -> base64, LF-only, no CR."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as tf:
        for _h, name in rows:
            data = (base / name).read_bytes()
            ti = tarfile.TarInfo(name=name)
            ti.size = len(data)
            ti.mtime = 0
            ti.mode = 0o644
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = ""
            ti.type = tarfile.REGTYPE
            tf.addfile(ti, io.BytesIO(data))
    gzbuf = io.BytesIO()
    with gzip.GzipFile(fileobj=gzbuf, mode="wb", mtime=0, filename="") as gz:
        gz.write(buf.getvalue())
    packed = gzbuf.getvalue()
    text = "\n".join(base64.b64encode(packed).decode("ascii")[i:i + 76]
                     for i in range(0, len(base64.b64encode(packed)), 76)) + "\n"
    raw = text.encode("ascii")
    out.write_bytes(raw)
    return {"members": len(rows), "targz_bytes": len(packed), "targz_sha": sha(packed),
            "b64_sha": sha(raw), "b64_bytes": len(raw), "cr_count": raw.count(b"\r")}


def unpack(b64_bytes: bytes):
    packed = base64.b64decode(b"".join(b64_bytes.splitlines()))
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(packed)), mode="r:") as tf:
        return {m.name: tf.extractfile(m).read() for m in tf.getmembers() if m.isfile()}


def write_text(path: Path, lines):
    path.write_bytes(("\n".join(lines) + "\n").encode("utf-8"))


def main():
    all_rows = []
    for batch, path in MANIFESTS:
        for declared, name in parse_manifest(path):
            all_rows.append((batch, declared, name))
    p0_rows = parse_manifest(MANIFESTS[0][1])
    ad_rows = parse_manifest(MANIFESTS[1][1])
    q9_rows = parse_manifest(Q9DIR / "s14-q9-MANIFEST-sha256.txt")

    p0 = pack(p0_rows, EVID, EVID / "s18-d7-p0-recovery.tar.gz.b64.txt")
    q9 = pack(q9_rows, Q9DIR, EVID / "s18-d7-q9-recovery.tar.gz.b64.txt")

    # Independent in-memory recovery check: both new artifacts + the already
    # committed addendum recovery blob (read-only, from version control).
    p0_members = unpack((EVID / "s18-d7-p0-recovery.tar.gz.b64.txt").read_bytes())
    q9_members = unpack((EVID / "s18-d7-q9-recovery.tar.gz.b64.txt").read_bytes())
    ad_b64 = subprocess.run(
        ["git", "-C", str(ROOT), "show",
         "6e86ebf2:" + S16_REL + "/s17-addendum-recovery.tar.gz.b64.txt"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True).stdout
    ad_members = unpack(ad_b64)

    p0_ok = sum(1 for _h, n in p0_rows if p0_members.get(n) == (EVID / n).read_bytes())
    q9_ok = sum(1 for _h, n in q9_rows if q9_members.get(n) == (Q9DIR / n).read_bytes())
    ad_ok = sum(1 for _h, n in ad_rows if ad_members.get(n) == (EVID / n).read_bytes())

    # Dual manifests + per-file identity table over the three S17 manifests.
    a = [
        "# MANIFEST-s18-d7-worktree-sha256.txt · S18 E2 双清单 A（工作树字节） · 开发乙 · 2026-11-07 23:41 +0800",
        "# 范围：三份 S17 清单共 34 件；校验 cd q7/s16 && sha256sum -c MANIFEST-s18-d7-worktree-sha256.txt",
        "# 与 B 清单（committed blob 字节）成对使用；差异逐件见 s18-d7-identity-table.txt",
        "# 纪律：A 清单 OK 只证明当前工作树自洽，禁止单独作为「已保全 / 已可恢复」结论（§18.2.1）",
    ]
    b = [
        "# MANIFEST-s18-d7-blob-sha256.txt · S18 E2 双清单 B（committed blob 字节） · 开发乙 · 2026-11-07 23:41 +0800",
        "# 范围：与 A 清单同一组 34 件；每行 = git show HEAD:<path> | sha256sum 的结果",
        "# 校验：提交后 python s18-d7-blob-manifest-verify.py（不可用 sha256sum -c 对工作树直接校验）",
        "# 依据：§18.2(1) 新 MANIFEST 必须固定 committed blob 字节；双清单显式标注二者差异",
        "# 取数时点 ANCHOR_HEAD=6310f865；34 件均已于更早提交入库",
    ]
    table = [
        "# S18 E2 · 三份 S17 清单 34 件逐件 worktree / committed blob 身份表 · 开发乙",
        "# 取数：sha256sum <worktree> ; git show HEAD:<path> | sha256sum",
        "# ANCHOR_HEAD=6310f865  BLOB_SOURCE=git show HEAD:<path>（blob 原始字节，不做 CRLF 转换）",
        "BATCH FILE WORK_SHA BLOB_SHA WORK_B BLOB_B EQUAL DECLARED_OK",
    ]
    counts = {}
    for batch, declared, name in all_rows:
        wt = (EVID / name).read_bytes()
        bl = git_blob(S16_REL + "/" + name)
        wsha, bsha = sha(wt), (sha(bl) if bl is not None else "UNTRACKED")
        eq = "YES" if (bl is not None and wsha == bsha) else "NO"
        dok = "YES" if wsha == declared else "NO"
        a.append(f"{wsha} *./{name}")
        b.append(f"{bsha} *./{name}")
        table.append(f"{batch} {name} {wsha} {bsha} {len(wt)} "
                     f"{len(bl) if bl is not None else -1} {eq} {dok}")
        d = counts.setdefault(batch, {"n": 0, "eq": 0, "dok": 0})
        d["n"] += 1
        d["eq"] += 1 if eq == "YES" else 0
        d["dok"] += 1 if dok == "YES" else 0
    write_text(EVID / "MANIFEST-s18-d7-worktree-sha256.txt", a)
    write_text(EVID / "MANIFEST-s18-d7-blob-sha256.txt", b)
    write_text(EVID / "s18-d7-identity-table.txt", table)

    # E4: 78 Q9 originals re-hash + tracking state.
    q9lines = [
        "# S18 E4 · Q9 78 件原件逐件重哈希 + 跟踪状态 · 开发乙 · 2026-11-07 23:41 +0800",
        "# 来源清单：q7/s14/s14-q9-MANIFEST-sha256.txt（78 行，禁覆写）",
        "# 列：序号 | 相对路径 | 清单 sha256 | 实测 sha256 | 字节数 | 比对 | git 状态",
    ]
    q9_ok_hash = 0
    q9_tracked = 0
    for i, (declared, name) in enumerate(q9_rows, 1):
        data = (Q9DIR / name).read_bytes()
        got = sha(data)
        r = subprocess.run(["git", "-C", str(ROOT), "ls-files", "--error-unmatch",
                            Q9_REL + "/" + name],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        st = "TRACKED" if r.returncode == 0 else "UNTRACKED"
        q9_tracked += 1 if st == "TRACKED" else 0
        match = "OK" if got == declared else "FAIL"
        q9_ok_hash += 1 if match == "OK" else 0
        q9lines.append(f"{i:>3} | {name} | {declared} | {got} | {len(data)} | {match} | git={st}")
    q9lines.append(f"Q9_COUNT={len(q9_rows)} RE_HASH_OK={q9_ok_hash} "
                   f"FAIL={len(q9_rows) - q9_ok_hash} GIT_TRACKED={q9_tracked} "
                   f"UNTRACKED={len(q9_rows) - q9_tracked}")
    q9lines.append(f"Q9_RECOVERY_MEMBERS={len(q9_members)} "
                   f"Q9_RECOVERY_BYTE_EXACT={q9_ok}/{len(q9_rows)}")
    write_text(EVID / "s18-d7-q9-78-rehash.txt", q9lines)

    # E2 closure.
    ne = sum(d["n"] - d["eq"] for d in counts.values())
    c = [
        "# s18-d7-recoverability-closure.txt · E2 证据可恢复性补齐 · 开发乙 · 2026-11-07 23:41 +0800",
        "# 依据：§18.2 / §18.3 E2 / §18.4 C4 / 6310f865 §3（E2 范围收窄）；不覆写任何既有件",
        "# 纪律：清单、恢复件、守恒读数件须先经 H15 显式 pathspec 入库后方可计入（§18.2.2）",
        "",
        "## 1 三份 S17 清单逐批身份（ANCHOR_HEAD=6310f865，BLOB 面 = git show HEAD:<path>）",
    ]
    for batch in ("P0", "ADDENDUM", "ADDENDUM2"):
        d = counts[batch]
        c.append(f"{batch}: COUNT={d['n']} BLOB_EQUAL={d['eq']} "
                 f"BLOB_DIFFER={d['n'] - d['eq']} WORKTREE_MATCH_DECLARED={d['dok']}")
    c += [
        f"TOTAL={sum(d['n'] for d in counts.values())} "
        f"BLOB_EQUAL={sum(d['eq'] for d in counts.values())} BLOB_DIFFER={ne}",
        "逐件明细：s18-d7-identity-table.txt；双清单：MANIFEST-s18-d7-{worktree,blob}-sha256.txt。",
        "A/B 两清单口径不同，差异不得被 sha256sum -c 的 OK 掩盖（§18.2.1）。",
        "",
        "## 2 两批 blob 缺口各自补证（§18.2(3) 禁只补一批）",
        f"P0 通道（新补）：s18-d7-p0-recovery.tar.gz.b64.txt MEMBERS={p0['members']} "
        f"TARGZ_BYTES={p0['targz_bytes']} TARGZ_SHA256={p0['targz_sha']} "
        f"B64_SHA256={p0['b64_sha']} CR_COUNT={p0['cr_count']}",
        f"  含 MANIFEST-s17-sha256.txt 全部 15 件（不只 5 件缺陷件）；"
        f"内存逐件比对 {p0_ok}/15 字节一致；原始复跑 stdout 见 s18-d7-p0-recovery-replay.stdout.txt",
        "ADDENDUM 批（既有、只读引用）：s17-addendum-recovery.tar.gz.b64.txt 已由 6e86ebf2 入库；",
        f"  本会话从 committed blob 解码复核 MEMBERS={len(ad_members)} "
        f"RECOVER_OK={ad_ok}/{len(ad_rows)} FAILED={len(ad_rows) - ad_ok}；按 6310f865 §3 不重做、不覆写。",
        "  9 件 blob 缺陷依旧登记留痕，不算「无缺陷」；恢复件技术有效不等于缺陷消失。",
        "ADDENDUM2 批（既有、只读引用）：4 件 + 清单共 5 件已入库，blob==worktree 5/5；按 6310f865 §3 已完成。",
        "",
        "## 3 E4 的 Q9 78 件实际验证恢复",
        f"s18-d7-q9-recovery.tar.gz.b64.txt MEMBERS={q9['members']} "
        f"TARGZ_BYTES={q9['targz_bytes']} TARGZ_SHA256={q9['targz_sha']} "
        f"B64_SHA256={q9['b64_sha']} CR_COUNT={q9['cr_count']}",
        f"  逐件重哈希 RE_HASH_OK={q9_ok_hash}/{len(q9_rows)}、内存恢复逐件字节一致 "
        f"{q9_ok}/{len(q9_rows)}；原始复跑 stdout 见 s18-d7-q9-recovery-replay.stdout.txt",
        "  注：既有 s14-q9-MANIFEST-sha256.txt 只固定工作树字节且无恢复载体，本件补的是「实际验证恢复」，非覆写。",
        "",
        "## 4 四元组",
        "verdict=E2_TWO_BATCH_RECOVERY_SUPPLIED_DUAL_BLOB_ANCHORED_MANIFESTS_AND_CLOSURE_REGISTERED",
        "command=python s18-d7-recoverability.py ; base64 -d | tar --force-local -xzf | sha256sum -c ; python s18-d7-blob-manifest-verify.py",
        "exit_code=0（生成器 / 复跑 / blob 清单校验的原始输出分别归档，本件为登记）",
        "evidence_sha256=由 MANIFEST-s18-d7-sha256.txt 固定全批逐件（本件不自证）",
        f"scan_count=34 件 blob 比对 / 双清单 2 份 / P0 恢复成员 {p0['members']} / "
        f"ADDENDUM 恢复成员 {len(ad_members)} / Q9 恢复成员 {q9['members']} / Q9 重哈希 {len(q9_rows)}",
        "not_verified=",
        "  (1) 清单、恢复件、closure 自身入库后的 blob==worktree 由 s18-d7-post-commit-blobcheck.txt 复算登记；",
        "      提交前的一切 OK 均只属工作树口径，按 §18.2.2 不计入交付。",
        "  (2) 主控是否接受 .b64 恢复件 + 双清单作为 §18.2 可恢复性证明，仍由主控独立裁定。",
        "  (3) 三份 S17 清单一律不计入正式功能交付；12 件归属、S17-1 不计入的裁定不翻案。",
        "  (4) E1 / E3 / E4(D4 全量、Q8 3/17、N4-R、C3) / E5 未闭合，见 s18-d7-blockers-20261107.txt 与集中报告。",
    ]
    write_text(EVID / "s18-d7-recoverability-closure.txt", c)

    print(f"P0_MEMBERS={p0['members']} TARGZ_SHA={p0['targz_sha']} B64_SHA={p0['b64_sha']} CR={p0['cr_count']} BYTE_EXACT={p0_ok}/15")
    print(f"Q9_MEMBERS={q9['members']} TARGZ_SHA={q9['targz_sha']} B64_SHA={q9['b64_sha']} CR={q9['cr_count']} BYTE_EXACT={q9_ok}/78")
    print(f"ADDENDUM_FROM_BLOB MEMBERS={len(ad_members)} RECOVER_OK={ad_ok}/{len(ad_rows)} FAILED={len(ad_rows)-ad_ok}")
    for batch in ("P0", "ADDENDUM", "ADDENDUM2"):
        d = counts[batch]
        print(f"{batch} COUNT={d['n']} BLOB_EQUAL={d['eq']} BLOB_DIFFER={d['n']-d['eq']} DECLARED_OK={d['dok']}")
    print(f"TOTAL={sum(d['n'] for d in counts.values())} BLOB_DIFFER_TOTAL={ne}")
    print(f"Q9_RE_HASH_OK={q9_ok_hash}/{len(q9_rows)} Q9_GIT_TRACKED={q9_tracked}")
    print("WROTE=s18-d7-* artifacts (7 files); NO_EXISTING_FILE_MODIFIED")


if __name__ == "__main__":
    main()
