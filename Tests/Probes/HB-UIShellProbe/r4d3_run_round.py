"""
r4d3_run_round.py - WO-20261025-HB-UISHELL-R4-D3 round supervisor and evidence sealer.

Runs one probe/audit round as a child process and seals an immutable, self-contained
receipt for it:

  * the exact commit/tree the binary was built from (read from the build manifest),
  * the compiler, its hash, the full -U argument and the dcc command line,
  * the complete argv and cwd the round actually ran with,
  * the PID, the wall-clock start/end and the real exit code as the OS reported them,
  * a per-file SHA-256 of every artifact the round produced.

Nothing in the receipt is transcribed by hand: every number comes from the child process
or from a file the child process wrote. A round is never re-run into an existing
directory, so no archive can be overwritten.

Usage:
  python r4d3_run_round.py --label normal1 --exe <exe> --build-dir <dir> --evidence <dir>
      [--program HB.UIShellProbe|UIShell.R4DpiThemeAudit] [--scenario normal]
      [--slowframe-ms 0] [--cwd <repo>] [--timeout-ms 600000]
      [--check-hc-restore]
"""
import argparse
import datetime
import hashlib
import json
import os
import pathlib
import subprocess
import sys
import uuid

TOOL_DIR = pathlib.Path(__file__).resolve().parent
DEFAULT_CWD = TOOL_DIR.parents[2]


def sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest().upper()


def iso_local() -> str:
    return datetime.datetime.now().astimezone().isoformat(timespec="milliseconds")


def hash_tree(root: pathlib.Path, skip_names) -> list:
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in skip_names]
        for name in sorted(filenames):
            if name in skip_names:
                continue
            p = pathlib.Path(dirpath) / name
            rel = p.relative_to(root).as_posix()
            out.append({"path": rel, "bytes": p.stat().st_size, "sha256": sha256_file(p)})
    return sorted(out, key=lambda e: e["path"])


def parse_probe_summary(log_path: pathlib.Path) -> dict:
    """Reads the probe's own summary lines out of its log - never re-typed by hand."""
    out = {}
    if not log_path.exists():
        return out
    for line in log_path.read_text(encoding="utf-8", errors="replace").splitlines():
        s = line.strip()
        if s.startswith("TOTAL="):
            parts = s.replace("TOTAL=", "").replace("FAIL=", "").split()
            if len(parts) >= 2:
                out["total"] = int(parts[0])
                out["fail"] = int(parts[1])
        elif s.startswith("RESULT:"):
            out["result"] = s.split(":", 1)[1].strip()
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", required=True)
    ap.add_argument("--exe", required=True)
    ap.add_argument("--build-dir", required=True)
    ap.add_argument("--evidence", required=True)
    ap.add_argument("--program", default="HB.UIShellProbe",
                    choices=["HB.UIShellProbe", "UIShell.R4DpiThemeAudit"])
    ap.add_argument("--scenario", default="normal")
    ap.add_argument("--slowframe-ms", default="0")
    ap.add_argument("--cwd", default=str(DEFAULT_CWD))
    ap.add_argument("--timeout-ms", type=int, default=600000)
    ap.add_argument("--check-hc-restore", action="store_true")
    args = ap.parse_args()

    exe = pathlib.Path(args.exe).resolve()
    build_dir = pathlib.Path(args.build_dir).resolve()
    evidence = pathlib.Path(args.evidence).resolve()
    cwd = pathlib.Path(args.cwd).resolve()

    if not exe.exists():
        print("FAIL[SCRIPT_ERROR] exe not found: %s" % exe)
        return 2
    build_manifest_path = build_dir / "build-manifest.json"
    if not build_manifest_path.exists():
        print("FAIL[SCRIPT_ERROR] build manifest not found: %s" % build_manifest_path)
        return 2
    build_manifest = json.loads(build_manifest_path.read_text(encoding="utf-8"))

    # The binary must be the one the build manifest sealed.
    exe_sha = sha256_file(exe)
    if exe_sha != build_manifest["exe"]["sha256"]:
        print("FAIL[EXE_HASH_MISMATCH] exe=%s manifest=%s" % (exe_sha, build_manifest["exe"]["sha256"]))
        return 2

    evidence.mkdir(parents=True, exist_ok=True)
    # Short id on purpose: the probe nests this name under both the evidence root and the
    # scratch root, and the US-05 state files live three levels below that. A 38-character
    # GUID pushed those paths past Windows MAX_PATH and the atomic write failed - that is a
    # harness defect, not a product defect, and it must never be able to redden a round.
    run_id = "%s-%s-%s" % (args.label,
                           datetime.datetime.now().strftime("%Y%m%d-%H%M%S"),
                           uuid.uuid4().hex[:8])
    run_dir = evidence / run_id
    if run_dir.exists():
        print("FAIL[SCRIPT_ERROR] run directory already exists: %s" % run_dir)
        return 2
    run_dir.mkdir(parents=True)

    log_path = run_dir / "probe.log"
    stdout_path = run_dir / "probe.stdout.log"
    supports_run_id = bool(build_manifest.get("probe_supports_run_id", False))

    # The scratch root deliberately lives outside the evidence tree. The US-05 state tests
    # write an atomic temp file named <state file>.<GUID>.tmp three levels below the scratch
    # root; nesting the scratch inside a deep evidence path pushed that name past Windows
    # MAX_PATH and reddened the round for a harness reason. Keeping the scratch root short
    # makes the state tests independent of how deep the evidence directory is.
    scratch_root = (pathlib.Path(__file__).resolve().parents[2] / ".tmp" / "r4d3" /
                    "scratch" / args.label)

    if args.program == "HB.UIShellProbe":
        argv = [str(exe),
                "--log=%s" % log_path,
                "--scratch=%s" % scratch_root,
                "--evidence=%s" % run_dir,
                "--slowframe-ms=%s" % args.slowframe_ms]
        if supports_run_id:
            argv.append("--run-id=%s" % run_id)
        if args.scenario and args.scenario != "normal":
            if supports_run_id:
                argv.append("--scenario=%s" % args.scenario)
            else:
                print("FAIL[SCRIPT_ERROR] --scenario needs a probe that supports it "
                      "(build %s)" % build_manifest.get("label"))
                return 2
    else:
        argv = [str(exe), "--out=%s" % run_dir]

    started_at = iso_local()
    with open(stdout_path, "wb") as stdout_file:
        proc = subprocess.Popen(argv, cwd=str(cwd), stdout=stdout_file,
                                stderr=subprocess.STDOUT)
        try:
            proc.wait(timeout=args.timeout_ms / 1000.0)
            timed_out = False
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
            timed_out = True
    ended_at = iso_local()
    exit_code = proc.returncode

    receipt = {
        "schema": "r4d3-run-receipt/v1",
        "label": args.label,
        "program": args.program,
        "run_id": run_id,
        "run_dir": str(run_dir),
        "commit": build_manifest["commit"],
        "tree": build_manifest["tree"],
        "build_dir": str(build_dir),
        "build_manifest_sha256": sha256_file(build_manifest_path),
        "compiler": build_manifest["compiler"],
        "dcc_argv": build_manifest["dcc_argv"],
        "ulist_sha256": build_manifest["ulist_sha256"],
        "source_manifest_sha256": build_manifest["source_manifest_sha256"],
        "exe": {"path": str(exe), "sha256": exe_sha},
        "command_argv": argv,
        "command_line": subprocess.list2cmdline(argv),
        "cwd": str(cwd),
        "scenario": args.scenario,
        "slow_frame_ms": args.slowframe_ms,
        "pid": proc.pid,
        "started_at": started_at,
        "ended_at": ended_at,
        "timeout_ms": args.timeout_ms,
        "timed_out": timed_out,
        "exit_code": exit_code,
        "probe_log_summary": parse_probe_summary(log_path),
        "tool": {"path": str(pathlib.Path(__file__).resolve()),
                 "sha256": sha256_file(pathlib.Path(__file__).resolve())},
    }

    # D3-3.1: an independent process confirms the system high-contrast state was restored,
    # after the audit process has already exited.
    hc_check = None
    if args.check_hc_restore:
        checker = TOOL_DIR / "r4d3_check_hc_restore.py"
        state_file = run_dir / "hc_state.json"
        out_file = run_dir / "hc-restore-independent.json"
        if state_file.exists():
            child = subprocess.run(
                [sys.executable, str(checker), "--state", str(state_file), "--out", str(out_file)],
                capture_output=True, text=True)
            hc_check = {"exit_code": child.returncode,
                        "stdout": child.stdout.strip()[-2000:],
                        "stderr": child.stderr.strip()[-2000:],
                        "state_file": str(state_file),
                        "receipt": str(out_file)}
        else:
            hc_check = {"error": "hc_state.json not found in %s" % run_dir}
    receipt["high_contrast_restore_check"] = hc_check

    # The probe names its own evidence subdirectory; record it so the receipt points at the
    # exact directory the child process wrote, whether it was supervisor-supplied or not.
    internal = [d.name for d in run_dir.iterdir() if d.is_dir()]
    receipt["probe_internal_run_id"] = internal[0] if len(internal) == 1 else internal

    receipt_path = run_dir / "receipt.json"
    receipt_path.write_text(json.dumps(receipt, indent=2, ensure_ascii=False), encoding="utf-8")
    exit_path = run_dir / "exit.txt"
    exit_path.write_text("%d\n" % exit_code, encoding="utf-8")

    manifest = {
        "schema": "r4d3-run-manifest/v1",
        "label": args.label,
        "run_id": run_id,
        "run_dir": str(run_dir),
        "commit": build_manifest["commit"],
        "tree": build_manifest["tree"],
        "exe_sha256": exe_sha,
        "exit_code": exit_code,
        "sealed_at": iso_local(),
        "files": hash_tree(run_dir, skip_names={"manifest.json"}),
    }
    (run_dir / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")

    s = receipt["probe_log_summary"]
    print("ROUND %s run_id=%s pid=%d exit=%d total=%s fail=%s result=%s dir=%s" % (
        args.label, run_id, proc.pid, exit_code, s.get("total"), s.get("fail"), s.get("result"),
        run_dir))
    if hc_check is not None:
        print("HC-RESTORE-CHECK exit=%s" % hc_check.get("exit_code"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
