"""
r4d3_build_clean.py - WO-20261025-HB-UISHELL-R4-D3 clean-archive build and build sealer
(D3-0.1).

Builds the probe from a git commit's clean archive - never from the working tree - and seals
a build manifest that binds:

  * the commit and tree the archive came from,
  * every source unit in that archive (relative path, bytes, SHA-256),
  * the compiler and its SHA-256,
  * the complete dcc command line including the full -U search path,
  * the compile log, its exit code and the resulting EXE hash.

Usage:
  python r4d3_build_clean.py --commit <sha> --label <tag> --out <evidence dir>
      [--dpr Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr]
"""
import argparse
import datetime
import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import sys

REPO = pathlib.Path(r"D:\_Progs\02Business\DeepBase")
GIT = r"D:\Programs\Git\cmd\git.exe"
DCC = r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe"
ARCHIVE_ROOT = REPO / ".tmp" / "r4d3"


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest().upper()


def iso_local() -> str:
    return datetime.datetime.now().astimezone().isoformat(timespec="milliseconds")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--commit", required=True)
    ap.add_argument("--label", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--dpr", default="Tests/Probes/HB-UIShellProbe/HB.UIShellProbe.dpr")
    args = ap.parse_args()

    commit = subprocess.check_output([GIT, "-C", str(REPO), "rev-parse", args.commit],
                                     text=True).strip()
    tree = subprocess.check_output([GIT, "-C", str(REPO), "rev-parse", commit + "^{tree}"],
                                   text=True).strip()

    archive_dir = ARCHIVE_ROOT / ("clean-" + args.label)
    if archive_dir.exists():
        shutil.rmtree(archive_dir)
    archive_dir.mkdir(parents=True)
    tar_bytes = subprocess.check_output([GIT, "-C", str(REPO), "archive", "--format=tar", commit])
    subprocess.run(["tar", "-x", "-C", str(archive_dir)], input=tar_bytes, check=True)

    # Every directory that holds Pascal sources becomes a -U entry, re-derived from the
    # archive itself so the search path cannot drift from the tree that was built.
    src_dirs = set()
    for dirpath, dirnames, filenames in os.walk(archive_dir):
        dirnames[:] = [d for d in dirnames if d not in ("__history", "__recovery")]
        if any(f.lower().endswith((".pas", ".dpr", ".dpk")) for f in filenames):
            src_dirs.add(pathlib.Path(dirpath))
    ulist_dirs = sorted(str(d) for d in src_dirs)
    ulist = ";".join(ulist_dirs)

    units = []
    for d in sorted(src_dirs):
        for f in sorted(os.listdir(d)):
            if f.lower().endswith((".pas", ".dpr", ".dpk")):
                p = pathlib.Path(d) / f
                units.append({"path": p.relative_to(archive_dir).as_posix(),
                              "bytes": p.stat().st_size,
                              "sha256": sha256_file(p)})

    out_dir = pathlib.Path(args.out).resolve()
    (out_dir / "dcu").mkdir(parents=True, exist_ok=True)
    dpr_path = archive_dir / args.dpr
    if not dpr_path.exists():
        print("FAIL[SCRIPT_ERROR] dpr not found in archive: %s" % args.dpr)
        return 2

    argv = [DCC, "-B", "--codepage:65001", "-U" + ulist,
            "-E" + str(out_dir), "-NU" + str(out_dir / "dcu"), str(dpr_path)]
    compile_log = out_dir / "compile-clean.log"
    started = iso_local()
    with open(compile_log, "wb") as lf:
        rc = subprocess.call(argv, cwd=str(REPO), stdout=lf, stderr=subprocess.STDOUT)
    ended = iso_local()

    exe = out_dir / (dpr_path.stem + ".exe")
    if not exe.exists():
        print("FAIL[BUILD] dcc exited %d and produced no exe" % rc)
        return 1

    ulist_path = out_dir / "ulist.txt"
    ulist_path.write_text(ulist + "\n", encoding="utf-8")
    (out_dir / "source-manifest.json").write_text(
        json.dumps({"commit": commit, "tree": tree, "dpr": args.dpr,
                    "source_units_in_clean_tree": len(units), "inputs": units},
                   indent=2, ensure_ascii=False), encoding="utf-8")

    # The old probe (pre-D3) has no --run-id switch; the runner must not pass it one.
    dpr_text = dpr_path.read_text(encoding="utf-8-sig", errors="replace")
    supports_run_id = "'run-id'" in dpr_text

    manifest = {
        "schema": "r4d3-build-manifest/v1",
        "label": args.label,
        "commit": commit,
        "tree": tree,
        "dpr": args.dpr,
        "source_units_in_clean_tree": len(units),
        "source_manifest_sha256": sha256_file(out_dir / "source-manifest.json"),
        "compiler": {"path": DCC, "sha256": sha256_file(pathlib.Path(DCC))},
        "dcc_argv": argv,
        "dcc_command_line": subprocess.list2cmdline(argv),
        "cwd": str(REPO),
        "compile_started_at": started,
        "compile_ended_at": ended,
        "compile_exit_code": rc,
        "compile_log": str(compile_log),
        "compile_log_sha256": sha256_file(compile_log),
        "ulist": str(ulist_path),
        "ulist_sha256": sha256_file(ulist_path),
        "ulist_dir_count": len(ulist_dirs),
        "exe": {"path": str(exe), "sha256": sha256_file(exe),
                "bytes": exe.stat().st_size},
        "archive_dir": str(archive_dir),
        "probe_supports_run_id": supports_run_id,
        "sealed_at": iso_local(),
        "tool": {"path": str(pathlib.Path(__file__).resolve()),
                 "sha256": sha256_file(pathlib.Path(__file__).resolve())},
    }
    (out_dir / "build-manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print("BUILD %s commit=%s units=%d dcc_exit=%d exe_sha=%s" % (
        args.label, commit, len(units), rc, manifest["exe"]["sha256"][:16]))
    return 0 if rc == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
