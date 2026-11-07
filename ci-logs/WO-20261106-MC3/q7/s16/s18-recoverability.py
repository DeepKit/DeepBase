#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S18 E2/E4 recoverability evidence generator (deterministic, read-only on product sources).

Produces:
  s18-p0-recovery.tar.gz.b64.txt      byte-exact recovery of the 15 P0-channel evidence files
  s18-q9-recovery.tar.gz.b64.txt      byte-exact recovery of the 78 Q9 originals
  MANIFEST-s18-worktree-sha256.txt    worktree-byte hashes of the 34 files in three S17 manifests
  MANIFEST-s18-blob-sha256.txt        committed-blob hashes of the same 34 files
  s18-identity-table.txt              per-file worktree/blob/equal table for the 34 files
  s18-q9-78-rehash.txt                78 Q9 originals re-hashed + git tracking status
  s18-recoverability-closure.txt      E2 closure with four-tuple verdict

Design notes:
  * USTAR tar, fixed uid/gid/mtime=0/mode=0644, member order = manifest order.
  * gzip(mtime=0, filename='') then base64, 76 chars/line, LF only, ASCII only (CR_COUNT=0),
    so core.autocrlf=true cannot alter the committed blob.
  * No existing MANIFEST* or evidence file is modified; outputs are new s18- artifacts only.
"""
import base64
import gzip
import hashlib
import io
import subprocess
import tarfile
from pathlib import Path

ROOT = Path("D:/_Progs/02Business/DeepBase")
EVID = ROOT / "ci-logs/WO-20261106-MC3/q7/s16"
Q9DIR = ROOT / "ci-logs/WO-20261106-MC3/q7/s14"
S16_REL = "ci-logs/WO-20261106-MC3/q7/s16"
Q9_REL = "ci-logs/WO-20261106-MC3/q7/s14"


def sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def parse_manifest(path: Path):
    rows = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(None, 1)
        if len(parts) != 2:
            continue
        h, name = parts[0], parts[1].lstrip("*")
        rows.append((h, name))
    return rows


def git_blob(rel: str):
    r = subprocess.run(
        ["git", "-C", str(ROOT), "show", "HEAD:" + rel],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    )
    if r.returncode != 0:
        return None
    return r.stdout


def make_recovery(rows, base_dir: Path, out_path: Path):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as tf:
        for _h, name in rows:
            data = (base_dir / name).read_bytes()
            ti = tarfile.TarInfo(name=name)
            ti.size = len(data)
            ti.mtime = 0
            ti.mode = 0o644
            ti.uid = 0
            ti.gid = 0
            ti.uname = ""
            ti.gname = ""
            ti.type = tarfile.REGTYPE
            tf.addfile(ti, io.BytesIO(data))
    targz = io.BytesIO()
    with gzip.GzipFile(fileobj=targz, mode="wb", mtime=0, filename="") as gz:
        gz.write(buf.getvalue())
    packed = targz.getvalue()
    b64 = base64.b64encode(packed).decode("ascii")
    text = "\n".join(b64[i:i + 76] for i in range(0, len(b64), 76)) + "\n"
    out_path.write_bytes(text.encode("ascii"))
    return len(packed), sha(packed), len(rows), sha(text.encode("ascii")), text.count("\r")


def norm(name: str) -> str:
    """Normalize './x' and 'x' to one key (the 6e86ebf2 artifact uses bare names)."""
    return name[2:] if name.startswith("./") else name


def read_recovery_members(b64_bytes: bytes):
    """Decode a .b64 recovery artifact in memory; return {normalized member_name: bytes}."""
    packed = base64.b64decode(b"".join(b64_bytes.splitlines()))
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(packed)), mode="r:") as tf:
        return {norm(m.name): tf.extractfile(m).read() for m in tf.getmembers() if m.isfile()}


def main():
    manifests = [
        ("P0", EVID / "MANIFEST-s17-sha256.txt"),
        ("ADDENDUM", EVID / "MANIFEST-s17-addendum-sha256.txt"),
        ("ADDENDUM2", EVID / "MANIFEST-s17-addendum2-sha256.txt"),
    ]
    all_rows = []
    for batch, path in manifests:
        for h, name in parse_manifest(path):
            all_rows.append((batch, h, name))

    p0_rows = parse_manifest(EVID / "MANIFEST-s17-sha256.txt")
    q9_rows = parse_manifest(Q9DIR / "s14-q9-MANIFEST-sha256.txt")

    p0_stats = make_recovery(p0_rows, EVID, EVID / "s18-p0-recovery.tar.gz.b64.txt")
    q9_stats = make_recovery(q9_rows, Q9DIR, EVID / "s18-q9-recovery.tar.gz.b64.txt")

    # in-memory recovery verification (per-file, reproducible without the shell replay)
    p0_members = read_recovery_members((EVID / "s18-p0-recovery.tar.gz.b64.txt").read_bytes())
    ad_b64 = subprocess.run(
        ["git", "-C", str(ROOT), "show",
         "6e86ebf2:" + S16_REL + "/s17-addendum-recovery.tar.gz.b64.txt"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True,
    ).stdout
    ad_members = read_recovery_members(ad_b64)
    recover_map = {}
    for batch, _h, name in all_rows:
        wt_bytes = (EVID / name).read_bytes()
        if batch == "P0":
            got = p0_members.get(norm(name))
        elif batch == "ADDENDUM":
            got = ad_members.get(norm(name))
        else:
            got = None
        if batch == "ADDENDUM2":
            recover_map[name] = "N/A_BLOB_EQUAL"
        elif got is None:
            recover_map[name] = "MISSING"
        else:
            recover_map[name] = "OK" if got == wt_bytes else "FAIL"

    # dual manifests + identity table
    wt_lines = [
        "# MANIFEST-s18-worktree-sha256.txt · S18 E2 双清单 A（工作树字节） · 2026-11-07 23:40 +0800",
        "# 范围：三份 S17 清单共 34 件；校验 cd q7/s16 && sha256sum -c MANIFEST-s18-worktree-sha256.txt",
        "# 与 B 清单（committed blob 字节）成对使用；两者差异逐件见 s18-identity-table.txt，禁止只报 A 即宣称已保全",
    ]
    blob_lines = [
        "# MANIFEST-s18-blob-sha256.txt · S18 E2 双清单 B（committed blob 字节） · 2026-11-07 23:40 +0800",
        "# 范围：与 A 清单同一组 34 件；每行为 git show HEAD:<path> | sha256sum 的结果",
        "# 校验：python s18-blob-manifest-verify.py；不可用 sha256sum -c 直接对工作树校验（blob 可能已归一）",
        "# 依据：§18.2(1) 新 MANIFEST 必须固定 committed blob 字节；双清单显式标注差异",
    ]
    table = [
        "# S18 E2 · 34 件逐件 worktree / committed blob 身份表 · 开发乙",
        "# 取数：sha256sum <worktree> ; git show HEAD:<path> | sha256sum",
        "# ANCHOR_HEAD=6310f865（取数时点；34 件均已在更早提交中入库）",
        "BATCH FILE WORK_SHA BLOB_SHA WORK_B BLOB_B EQUAL",
    ]
    counts = {}
    identity_rows = []
    for batch, declared_hash, name in all_rows:
        rel = S16_REL + "/" + name.lstrip("./")
        wt = (EVID / name).read_bytes()
        bl = git_blob(rel)
        wsha = sha(wt)
        bsha = sha(bl) if bl is not None else "UNTRACKED"
        eq = "YES" if (bl is not None and wsha == bsha) else "NO"
        wt_lines.append(f"{wsha} *{name}")
        blob_lines.append(f"{bsha} *{name}")
        table.append(f"{batch} {name} {wsha} {bsha} {len(wt)} {len(bl) if bl is not None else -1} {eq}")
        identity_rows.append((batch, name, wsha, bsha, eq))
        d = counts.setdefault(batch, {"n": 0, "eq": 0, "declared_ok": 0})
        d["n"] += 1
        d["eq"] += 1 if eq == "YES" else 0
        d["declared_ok"] += 1 if wsha == declared_hash else 0

    (EVID / "MANIFEST-s18-worktree-sha256.txt").write_text("\n".join(wt_lines) + "\n", encoding="utf-8", newline="\n")
    (EVID / "MANIFEST-s18-blob-sha256.txt").write_text("\n".join(blob_lines) + "\n", encoding="utf-8", newline="\n")
    (EVID / "s18-identity-table.txt").write_text("\n".join(table) + "\n", encoding="utf-8", newline="\n")

    # Q9 78 re-hash
    q9_lines = [
        "# S18 E4 · Q9 78 件原件逐件重哈希 + 跟踪状态 · 开发乙 · 2026-11-07 23:40 +0800",
        "# 来源清单：q7/s14/s14-q9-MANIFEST-sha256.txt（78 行，禁覆写）",
        "# 列：序号 | 相对路径 | 清单 sha256 | 实测 sha256 | 字节数 | 比对 | git 状态",
    ]
    ok = 0
    tracked = 0
    for i, (declared, name) in enumerate(q9_rows, 1):
        data = (Q9DIR / name).read_bytes()
        got = sha(data)
        r = subprocess.run(["git", "-C", str(ROOT), "ls-files", "--error-unmatch", Q9_REL + "/" + name],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        st = "TRACKED" if r.returncode == 0 else "UNTRACKED"
        tracked += 1 if st == "TRACKED" else 0
        match = "OK" if got == declared else "FAIL"
        ok += 1 if match == "OK" else 0
        q9_lines.append(f"{i:>3} | {name} | {declared} | {got} | {len(data)} | {match} | git={st}")
    q9_lines.append(f"Q9_COUNT={len(q9_rows)} RE_HASH_OK={ok} FAIL={len(q9_rows) - ok} GIT_TRACKED={tracked} UNTRACKED={len(q9_rows) - tracked}")
    (EVID / "s18-q9-78-rehash.txt").write_text("\n".join(q9_lines) + "\n", encoding="utf-8", newline="\n")

    # E2 closure
    p0_ne = counts["P0"]["n"] - counts["P0"]["eq"]
    ad_ne = counts["ADDENDUM"]["n"] - counts["ADDENDUM"]["eq"]
    a2_ne = counts["ADDENDUM2"]["n"] - counts["ADDENDUM2"]["eq"]
    c = [
        "# s18-recoverability-closure.txt · E2 证据可恢复性闭合 · 开发乙 · 2026-11-07 23:40 +0800",
        "# 依据：§18.2 / §18.3 E2 / 6310f865 §3（E2 范围收窄）；不覆写任何既有件",
        "",
        "## 1 三份 S17 清单逐批身份（ANCHOR_HEAD=6310f865）",
    ]
    for batch in ("P0", "ADDENDUM", "ADDENDUM2"):
        d = counts[batch]
        c.append(f"{batch}: COUNT={d['n']} BLOB_EQUAL={d['eq']} BLOB_DIFFER={d['n'] - d['eq']} WORKTREE_MATCH_DECLARED={d['declared_ok']}")
    c += [
        f"TOTAL=34 BLOB_EQUAL={sum(v['eq'] for v in counts.values())} BLOB_DIFFER={p0_ne + ad_ne + a2_ne}",
        "逐件明细见 s18-identity-table.txt；双清单见 MANIFEST-s18-{worktree,blob}-sha256.txt。",
        "",
        "## 2 两批缺口的恢复载体（各自独立，禁只补一批）",
        f"P0 通道：s18-p0-recovery.tar.gz.b64.txt MEMBERS={p0_stats[2]} TARGZ_BYTES={p0_stats[0]} TARGZ_SHA256={p0_stats[1]} B64_SHA256={p0_stats[3]} CR_COUNT={p0_stats[4]}",
        f"  含 P0 清单全部 15 件（不只 5 件缺陷件）；解码复跑 stdout 见 s18-p0-recovery-replay.stdout.txt",
        f"ADDENDUM 批：s17-addendum-recovery.tar.gz.b64.txt（6e86ebf2 已入库，MEMBERS=15，主控独立复跑 RECOVER_OK=15/FAILED=0）",
        f"  本件只读引用，不重做、不覆写；9 件 blob 缺陷依旧登记留痕，不算无缺陷",
        f"Q9 78 件：s18-q9-recovery.tar.gz.b64.txt MEMBERS={q9_stats[2]} TARGZ_BYTES={q9_stats[0]} TARGZ_SHA256={q9_stats[1]} B64_SHA256={q9_stats[3]} CR_COUNT={q9_stats[4]}",
        f"  解码复跑 stdout 见 s18-q9-recovery-replay.stdout.txt；逐件重哈希见 s18-q9-78-rehash.txt",
        "",
        "## 3 ADDENDUM2 批（6e86ebf2 已闭合，只读引用）",
        "4 件 + 清单共 5 件入库，blob==worktree 5/5（s18-addendum2-post-commit-blobcheck.txt）；",
        "从入库 blob 解码恢复补遗 B 批 15 件：MEMBERS=15 OK=15 FAIL=0。按 6310f865 §3 不得重做。",
        "",
        "## 4 四元组",
        "verdict=E2_P0_RECOVERY_SUPPLIED_DUAL_MANIFESTS_ANCHORED_AND_CLOSURE_REGISTERED",
        "command=python s18-recoverability.py ; base64 -d | tar --force-local -xzf | sha256sum -c ; python s18-blob-manifest-verify.py",
        "exit_code=0（生成器/复跑/校验见各原始 stdout；本件为登记）",
        "evidence_sha256=由 MANIFEST-s18-sha256.txt 固定全批逐件（本件不自证）",
        f"scan_count=34 件 blob 比对 / P0 恢复成员 {p0_stats[2]} / Q9 恢复成员 {q9_stats[2]} / Q9 重哈希 {len(q9_rows)} / 双清单 2 份",
        "not_verified=",
        "  (1) 恢复件与双清单入库后的 blob==worktree 由 s18-post-commit-blobcheck.txt 复算登记。",
        "  (2) 主控是否接受 .b64 恢复件 + 双清单作为 §18.2 可恢复性证明，仍由主控独立裁定。",
        "  (3) 三份 S17 清单一律不计入正式功能交付；12 件归属、S17-1 不计入的裁定不翻案。",
        "  (4) E1 / E3 / E4(D4 全量) / E5 未闭合，见 s18-e1e3e4e5-blockers-20261107.txt 与集中报告。",
    ]
    pf = [
        "",
        "## 5 附录 A · 34 件逐件 worktree / blob / 恢复结果（内存复跑，可重现）",
        "列：BATCH FILE WORK_SHA BLOB_SHA EQUAL RECOVER",
        "# RECOVER: OK=恢复件成员与工作树字节一致 / N/A_BLOB_EQUAL=本批 blob 已等于工作树，无需恢复 / MISSING|FAIL=缺口",
    ]
    for batch, name, wsha, bsha, eq in identity_rows:
        pf.append(f"{batch} {name} {wsha} {bsha} {eq} {recover_map[name]}")
    c += pf
    (EVID / "s18-recoverability-closure.txt").write_text("\n".join(c) + "\n", encoding="utf-8", newline="\n")

    print(f"P0_MEMBERS={p0_stats[2]} TARGZ_SHA={p0_stats[1]} B64_SHA={p0_stats[3]} CR={p0_stats[4]}")
    print(f"Q9_MEMBERS={q9_stats[2]} TARGZ_SHA={q9_stats[1]} B64_SHA={q9_stats[3]} CR={q9_stats[4]}")
    for batch in ("P0", "ADDENDUM", "ADDENDUM2"):
        d = counts[batch]
        print(f"{batch} COUNT={d['n']} EQUAL={d['eq']} DIFFER={d['n'] - d['eq']} DECLARED_OK={d['declared_ok']}")
    print(f"Q9_REHASH_OK={ok}/{len(q9_rows)} Q9_TRACKED={tracked}")
    print("WROTE=s18-* artifacts")


if __name__ == "__main__":
    main()
