"""WO-20261018-HB-JUDGE-001 R14-D - the real command-line integration matrix.

Every step below starts the ACTUAL verification entry
(run_judge_verification.py) as a child through the same native boundary the
entry uses for its own children. The two product entries (probe + consume
sample) are force-built from the real sources. Control steps replace ONLY the
probe source in a throw-away source root copied from the real run's frozen
tree, and say so in their step label: they test the result protocol, not the
product.

The control compiler is likewise protocol-only. It is never used for a step
that claims the real entries ran.

Every step keeps its own raw stdout/stderr, launch record, run-NNN summary and
entry stage records. A first failure is never overwritten: the same-directory
case runs twice and hashes run-001 before and after run-002.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
import traceback
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from run_judge_verification import (  # noqa: E402
    DESKTOP_DEFAULT,
    finalize_record,
    invoke_proc,
    sha256_file,
    utcnow,
)

PY = sys.executable
REPO = Path(__file__).resolve().parents[3]
PROBE_DIR = REPO / "Tests" / "Probes" / "HB-JudgeProbe"
ENTRY = PROBE_DIR / "run_judge_verification.py"
SELFCHECK = PROBE_DIR / "Run-JudgeSelfCheck.py"
CONTROL_DIR = PROBE_DIR / "Controls"
PROTOCOL_TEMPLATE = CONTROL_DIR / "HB.JudgeProtocolControl.dpr"
COMPILER_TEMPLATE = CONTROL_DIR / "HB.JudgeControlCompiler.dpr"
DEFAULT_COMPILER = (
    r"D:\Program Files (x86)\Embarcadero\Studio\23.0\bin64\dcc64.exe")
DEFAULT_MUTANTS = (
    REPO / "ci-logs" / "WO-20261018-HB-JUDGE-001" /
    "review-r13-20261020-212911" / "developer-mutants")
PROBE = "HB.JudgeProbe"
CONSUME = "HB.JudgeConsumeSample"
MUTANT_IDS = ["cancel-lock-inside", "release-lock-inside",
              "drop-option-fingerprint"]


def add(checks: list, name: str, ok: bool, actual=None) -> None:
    checks.append({"check": name, "ok": bool(ok), "actual": actual})


def expect_exit(actual, spec: str) -> bool:
    if spec == "zero":
        return actual == 0
    if spec == "one":
        return actual == 1
    return actual is not None and actual != 0


def load_run(evidence: Path) -> tuple[Path | None, dict | None]:
    runs = sorted(p for p in evidence.glob("run-*") if p.is_dir())
    if not runs:
        return None, None
    run_root = runs[-1]
    path = run_root / "run-summary.json"
    if not path.exists():
        return run_root, None
    return run_root, json.loads(path.read_text(encoding="utf-8"))


def entry_result(summary: dict | None, name: str) -> dict:
    for item in (summary or {}).get("entries", []):
        if item.get("entry") == name:
            return item
    return {}


def check_entry(checks: list, summary: dict | None, name: str,
                want: dict) -> None:
    item = entry_result(summary, name)
    add(checks, f"{name}.present", bool(item))
    if not item:
        return
    if "classification" in want:
        add(checks, f"{name}.classification",
            item.get("classification") == want["classification"],
            item.get("classification"))
    if "build" in want:
        add(checks, f"{name}.build",
            (item.get("build") or {}).get("classification") == want["build"],
            (item.get("build") or {}).get("classification"))
    parsed = item.get("parsed") or {}
    for key in ("declared_count", "declared_fail", "result", "line_count"):
        if key in want:
            add(checks, f"{name}.{key}", parsed.get(key) == want[key],
                parsed.get(key))
    if "validation_ok" in want:
        add(checks, f"{name}.validation_ok",
            bool((item.get("validation") or {}).get("ok"))
            == want["validation_ok"])
    if "run_exit" in want:
        add(checks, f"{name}.run_exit",
            (item.get("run") or {}).get("exit_unsigned") == want["run_exit"],
            (item.get("run") or {}).get("exit_unsigned"))
    if "build_exit" in want:
        add(checks, f"{name}.build_exit",
            (item.get("build") or {}).get("exit_unsigned") == want["build_exit"],
            (item.get("build") or {}).get("exit_unsigned"))


def check_desktop(checks: list, summary: dict | None, want: dict) -> None:
    desktop = (summary or {}).get("desktop") or {}
    add(checks, "desktop.ok", desktop.get("ok") == want["ok"],
        desktop.get("ok"))
    if "probe_build" in want:
        add(checks, "desktop.probe_build",
            desktop.get("probe_build_classification") == want["probe_build"],
            desktop.get("probe_build_classification"))
    readback = desktop.get("readback") or {}
    add(checks, "desktop.readback_ok",
        readback.get("readback_ok") == want["ok"],
        readback.get("readback_ok"))
    for name in want.get("reject", ()):
        add(checks, "desktop.reject." + name,
            (readback.get("checks") or {}).get(name) is False,
            (readback.get("checks") or {}).get(name))
    if "record_exit" in want:
        add(checks, "desktop.record_exit",
            (readback.get("record") or {}).get("exit_unsigned")
            == want["record_exit"],
            (readback.get("record") or {}).get("exit_unsigned"))
    if want["ok"]:
        add(checks, "desktop.matches_request",
            (readback.get("checks") or {}).get("matches_request") is True)


def check_mutants(checks: list, summary: dict | None, want: dict) -> None:
    mutants = (summary or {}).get("mutants") or {}
    add(checks, "mutants.status", mutants.get("status") == want["status"],
        mutants.get("status"))
    items = mutants.get("items") or []
    add(checks, "mutants.count", len(items) == len(MUTANT_IDS), len(items))
    by_id = {item.get("id"): item for item in items}
    for mid in MUTANT_IDS:
        item = by_id.get(mid)
        add(checks, f"mutant.{mid}.present", bool(item))
        if not item:
            continue
        if want.get("rejected"):
            add(checks, f"mutant.{mid}.status",
                item.get("status") == "REJECTED", item.get("status"))
            entry = item.get("entry_result") or {}
            parsed = entry.get("parsed") or {}
            delta = item.get("delta") or {}
            add(checks, f"mutant.{mid}.classification",
                entry.get("classification") == "PROTOCOL_MISMATCH",
                entry.get("classification"))
            add(checks, f"mutant.{mid}.count",
                parsed.get("declared_count") == 140,
                parsed.get("declared_count"))
            add(checks, f"mutant.{mid}.fail",
                parsed.get("declared_fail") == 1,
                parsed.get("declared_fail"))
            add(checks, f"mutant.{mid}.line_count",
                parsed.get("line_count") == 3,
                parsed.get("line_count"))
            add(checks, f"mutant.{mid}.accepted",
                delta.get("accepted") is False, delta.get("accepted"))
        elif want.get("accepted"):
            add(checks, f"mutant.{mid}.status",
                item.get("status") == "ACCEPTED", item.get("status"))
            entry = item.get("entry_result") or {}
            parsed = entry.get("parsed") or {}
            delta = item.get("delta") or {}
            add(checks, f"mutant.{mid}.classification",
                entry.get("classification") == "TEST_FAILED",
                entry.get("classification"))
            add(checks, f"mutant.{mid}.count",
                parsed.get("declared_count") == 140,
                parsed.get("declared_count"))
            add(checks, f"mutant.{mid}.fail",
                parsed.get("declared_fail") == 1,
                parsed.get("declared_fail"))
            add(checks, f"mutant.{mid}.migrated",
                delta.get("migrated") == [item.get("expect")],
                delta.get("migrated"))
            add(checks, f"mutant.{mid}.new_failures",
                delta.get("new_failures") == [item.get("expect")],
                delta.get("new_failures"))
            add(checks, f"mutant.{mid}.accepted",
                delta.get("accepted") is True, delta.get("accepted"))
        else:
            add(checks, f"mutant.{mid}.status",
                item.get("status") == "NOT_RUN", item.get("status"))
            add(checks, f"mutant.{mid}.reason", bool(item.get("reason")),
                item.get("reason"))


def outcome(summary: dict | None) -> dict:
    """Compact machine outcome; the full summary stays on disk."""
    if not summary:
        return {}
    entries = {}
    for item in summary.get("entries", []):
        parsed = item.get("parsed") or {}
        entries[item.get("entry")] = {
            "classification": item.get("classification"),
            "build": (item.get("build") or {}).get("classification"),
            "build_exit": (item.get("build") or {}).get("exit_unsigned"),
            "count": parsed.get("declared_count"),
            "fail": parsed.get("declared_fail"),
            "result": parsed.get("result"),
            "run_exit": (item.get("run") or {}).get("exit_unsigned"),
            "validation_ok": bool((item.get("validation") or {}).get("ok")),
        }
    mutants = summary.get("mutants") or {}
    return {
        "result": summary.get("result"),
        "failures": summary.get("failures"),
        "entries": entries,
        "desktop_ok": (summary.get("desktop") or {}).get("ok"),
        "mutants_status": mutants.get("status"),
        "mutants": {item.get("id"): item.get("status")
                    for item in mutants.get("items", [])},
    }


def verify_cli_step(checks: list, summary: dict | None, spec: dict,
                    proc: dict) -> None:
    add(checks, "cli.exited", proc.get("execution_status") == "EXITED",
        proc.get("execution_status"))
    add(checks, "cli.not_timed_out", not proc.get("timed_out"))
    add(checks, "cli.exit", expect_exit(proc.get("exit_unsigned"),
                                        spec["expect_exit"]),
        proc.get("exit_unsigned"))
    add(checks, "summary.present", summary is not None)
    if summary is None:
        return
    manifest = summary.get("source_manifest") or []
    tool = next((x for x in manifest
                 if x.get("path", "").endswith("run_judge_verification.py")),
                {})
    add(checks, "identity.tool-frozen",
        bool(tool) and summary.get("tool_sha256") == tool.get("sha256"),
        summary.get("tool_sha256"))
    compiler_sha = sha256_file(Path(spec["compiler"])) \
        if Path(spec["compiler"]).is_file() else ""
    add(checks, "identity.compiler",
        (summary.get("compiler") or {}).get("sha256") == compiler_sha,
        (summary.get("compiler") or {}).get("sha256"))
    add(checks, "summary.result", summary.get("result") == spec["result"],
        summary.get("result"))
    if "failures" in spec:
        add(checks, "summary.failures",
            summary.get("failures") == spec["failures"],
            summary.get("failures"))
    for name, want in spec.get("entries", {}).items():
        check_entry(checks, summary, name, want)
    if "desktop" in spec:
        check_desktop(checks, summary, spec["desktop"])
    if "mutants" in spec:
        check_mutants(checks, summary, spec["mutants"])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", default=DEFAULT_COMPILER)
    parser.add_argument("--mutant-dir", default=str(DEFAULT_MUTANTS))
    parser.add_argument("--out", required=True)
    args = parser.parse_args()

    compiler = str(Path(args.compiler).resolve())
    mutant_dir = Path(args.mutant_dir).resolve()
    base_out = Path(args.out).resolve()
    stamp = utcnow().replace(":", "").replace("+", "_")
    out = base_out / ("matrix-" + stamp)
    out.mkdir(parents=True, exist_ok=False)
    cli_root = out / "cli"
    cli_root.mkdir()

    matrix: dict = {
        "schema": "hb-judge-r14-matrix/v1",
        "protocol_version": 1,
        "tool_sha256": sha256_file(Path(__file__).resolve()),
        "entry_sha256": sha256_file(ENTRY),
        "selfcheck_sha256": sha256_file(SELFCHECK),
        "repo": str(REPO),
        "python": PY,
        "compiler": {"path": compiler,
                     "sha256": sha256_file(Path(compiler))
                     if Path(compiler).is_file() else ""},
        "mutant_dir": str(mutant_dir),
        "mutant_sources": {},
        "control_templates": {
            "protocol": {"path": str(PROTOCOL_TEMPLATE),
                         "sha256": sha256_file(PROTOCOL_TEMPLATE)},
            "compiler": {"path": str(COMPILER_TEMPLATE),
                         "sha256": sha256_file(COMPILER_TEMPLATE)},
        },
        "out": str(out),
        "utc_start": utcnow(),
        "utc_end": None,
        "steps": [],
        "failures": 0,
        "result": "FAIL",
        "script_error": None,
        "not_verified": [
            "Control steps use a protocol-only probe replacement and a "
            "protocol-only control compiler; they do not claim product "
            "behavior.",
            "This matrix covers the offline synthetic provider only.",
        ],
    }

    print(f"out     : {out}")
    print(f"compiler: {compiler}")

    try:
        if not Path(compiler).is_file():
            raise RuntimeError(f"compiler not found: {compiler}")
        for mid in MUTANT_IDS:
            path = mutant_dir / (mid + ".pas")
            if not path.exists():
                raise RuntimeError(f"mutant source missing: {path}")
            matrix["mutant_sources"][mid] = {
                "path": str(path), "sha256": sha256_file(path)}

        # Build the protocol-only control compiler once.
        control_build = out / "control-build"
        build_dir = control_build / "bin"
        dcu_dir = control_build / "dcu"
        build_dir.mkdir(parents=True, exist_ok=True)
        dcu_dir.mkdir(parents=True, exist_ok=True)
        build_argv = [compiler, "-B", "-E" + str(build_dir),
                      "-NU" + str(dcu_dir), str(COMPILER_TEMPLATE)]
        build_rec = invoke_proc("control-compiler-build", build_argv, out,
                                control_build / "record", 120)
        control_exe = build_dir / "HB.JudgeControlCompiler.exe"
        control_ok = (build_rec.get("exit_unsigned") == 0
                      and not build_rec.get("timed_out")
                      and control_exe.exists())
        finalize_record(build_rec, control_build / "record",
                        "BUILD_PASS" if control_ok else "BUILD_FAILED")
        matrix["control_compiler"] = {
            "path": str(control_exe) if control_ok else None,
            "sha256": sha256_file(control_exe) if control_ok else "",
            "build_classification": "BUILD_PASS" if control_ok else
                                    "BUILD_FAILED",
        }
        if not control_ok:
            raise RuntimeError("protocol-only control compiler did not build")

        # A non-PE file with an .exe name: CreateProcessW must reject it.
        dummy = out / "not-an-executable.exe"
        dummy.write_bytes(b"this is not a PE file")
        matrix["launch_failure_fixture"] = {
            "path": str(dummy), "sha256": sha256_file(dummy)}

        # Real run first: it also supplies the frozen tree for controls.
        real_dir = cli_root / "real-normal"
        real_spec = {
            "id": "real-normal", "kind": "REAL",
            "source_root": REPO, "compiler": compiler, "timeout": 300,
            "evidence": real_dir / "evidence", "proc_timeout": 900,
            "expect_exit": "zero", "result": "PASS", "failures": 0,
            "entries": {
                PROBE: {"classification": "PASS", "build": "PASS",
                        "build_exit": 0, "declared_count": 140,
                        "declared_fail": 0, "result": "PASS",
                        "validation_ok": True, "run_exit": 0},
                CONSUME: {"classification": "PASS", "build": "PASS",
                          "build_exit": 0, "declared_count": 11,
                          "declared_fail": 0, "result": "PASS",
                          "validation_ok": True, "run_exit": 0},
            },
            "desktop": {"ok": True, "probe_build": "PASS"},
        }
        real_rec = run_cli_step(real_spec, out)
        real_proc, real_summary, real_check = real_rec
        record_step(matrix, real_spec, real_rec, "CLI")
        if real_check["status"] != "PASS":
            raise RuntimeError(
                "the real baseline did not pass; controls would be "
                "meaningless")

        # The three real mutants through the same actual CLI. Each must add
        # exactly one failure to an otherwise clean 140/0 baseline.
        mutant_spec = {
            "id": "real-mutants", "kind": "REAL",
            "source_root": REPO, "compiler": compiler, "timeout": 300,
            "evidence": cli_root / "real-mutants" / "evidence",
            "proc_timeout": 900, "expect_exit": "zero", "result": "PASS",
            "failures": 0,
            "entries": {
                PROBE: {"classification": "PASS", "build": "PASS",
                        "declared_count": 140, "declared_fail": 0,
                        "result": "PASS", "validation_ok": True,
                        "run_exit": 0},
                CONSUME: {"classification": "PASS", "build": "PASS",
                          "declared_count": 11, "declared_fail": 0,
                          "result": "PASS", "validation_ok": True,
                          "run_exit": 0},
            },
            "desktop": {"ok": True, "probe_build": "PASS"},
            "mutants": {"status": "PASS", "accepted": True},
            "mutants_enabled": True, "mutant_dir": str(mutant_dir),
        }
        mutant_rec = run_cli_step(mutant_spec, out)
        record_step(matrix, mutant_spec, mutant_rec, "CLI")
        if mutant_rec[2]["status"] != "PASS":
            raise RuntimeError(
                "the real mutant run did not pass; later controls would be "
                "misleading")

        # Control source root: the REAL frozen tree with probe & consume DPRs
        # replaced, so every dependency/hash except the control is identical.
        frozen = Path(real_summary["run_root"]) / "frozen"
        control_root = out / "control-source"
        shutil.copytree(frozen, control_root)
        control_dpr = (control_root / "Tests" / "Probes" / "HB-JudgeProbe" /
                       "HB.JudgeProbe.dpr")
        shutil.copyfile(PROTOCOL_TEMPLATE, control_dpr)
        control_consume_dpr = (control_root / "Tests" / "Probes" / "HB-JudgeProbe" /
                               "HB.JudgeConsumeSample.dpr")
        shutil.copyfile(PROTOCOL_TEMPLATE, control_consume_dpr)
        matrix["control_source_root"] = str(control_root)
        matrix["control_dpr_sha256"] = sha256_file(control_dpr)
        matrix["control_consume_dpr_sha256"] = sha256_file(control_consume_dpr)
        print(f"control root: {control_root}")

        steps: list[dict] = []

        def control_step(cid: str, mode: str, **extra) -> dict:
            spec = {
                "id": cid, "kind": "CONTROL(protocol-only)",
                "source_root": control_root, "compiler": compiler,
                "timeout": extra.pop("timeout", 300),
                "evidence": cli_root / cid / "evidence",
                "proc_timeout": 900,
                "env": {"JUDGE_CONTROL_MODE": mode},
                "expect_exit": extra.pop("expect_exit", "one"),
                "result": extra.pop("result", "FAIL"),
                "failures": extra.pop("failures", 1),
                "entries": {
                    CONSUME: {"classification": "PASS", "build": "PASS",
                              "declared_count": 11, "declared_fail": 0,
                              "result": "PASS", "validation_ok": True,
                              "run_exit": 0},
                },
                "desktop": {"ok": True, "probe_build": "PASS"},
            }
            spec["entries"][PROBE] = extra.pop("probe")
            spec.update(extra)
            return spec

        def consume_control_step(cid: str, consume_mode: str, **extra) -> dict:
            spec = {
                "id": cid, "kind": "CONTROL(protocol-consume)",
                "source_root": control_root, "compiler": compiler,
                "timeout": extra.pop("timeout", 300),
                "evidence": cli_root / cid / "evidence",
                "proc_timeout": 900,
                "env": {
                    "JUDGE_CONTROL_MODE": "legal-pass",
                    "JUDGE_CONSUME_CONTROL_MODE": consume_mode,
                },
                "expect_exit": extra.pop("expect_exit", "one"),
                "result": extra.pop("result", "FAIL"),
                "failures": extra.pop("failures", 1),
                "entries": {
                    PROBE: {"classification": "PASS", "build": "PASS",
                            "declared_count": 2, "declared_fail": 0,
                            "result": "PASS", "validation_ok": True,
                            "run_exit": 0},
                },
                "desktop": {"ok": True, "probe_build": "PASS"},
            }
            spec["entries"][CONSUME] = extra.pop("consume")
            spec.update(extra)
            return spec

        # --- Probe protocol controls ---
        steps.append(control_step(
            "ctl-legal-pass", "legal-pass", expect_exit="zero",
            result="PASS", failures=0,
            probe={"classification": "PASS", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": True, "run_exit": 0}))
        steps.append(control_step(
            "ctl-legal-repeated-labels", "legal-repeated-labels",
            expect_exit="zero", result="PASS", failures=0,
            probe={"classification": "PASS", "build": "PASS",
                   "declared_count": 3, "declared_fail": 0,
                   "result": "PASS", "validation_ok": True, "run_exit": 0}))
        steps.append(control_step(
            "ctl-clean-fail", "clean-fail",
            probe={"classification": "TEST_FAILED", "build": "PASS",
                   "declared_count": 1, "declared_fail": 1,
                   "result": "FAIL", "validation_ok": True, "run_exit": 1}))
        steps.append(control_step(
            "ctl-duplicate-same", "duplicate-same",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-pass-then-fail", "pass-then-fail",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-fail-then-pass", "fail-then-pass",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 1,
                   "result": "FAIL", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-contradictory", "contradictory",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-result-mismatch", "result-mismatch",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 1, "declared_fail": 1,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-summary-result-mismatch", "summary-result-mismatch",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 1, "declared_fail": 0,
                   "result": "FAIL", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-trailing-fail", "trailing-fail",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 1, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-inflated", "inflated",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 140, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False,
                   "line_count": 3, "run_exit": 0}))
        steps.append(control_step(
            "ctl-no-summary", "no-summary",
            probe={"classification": "NO_SUMMARY", "build": "PASS",
                   "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-exit-mismatch", "exit-mismatch",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 1, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 7}))
        steps.append(control_step(
            "ctl-timeout", "timeout", timeout=20,
            probe={"classification": "TIMED_OUT", "build": "PASS",
                   "validation_ok": False}))
        steps.append(control_step(
            "ctl-native-142", "native-142",
            probe={"classification": "NATIVE_EXCEPTION", "build": "PASS",
                   "validation_ok": False}))
        steps.append(control_step(
            "ctl-native-0005", "native-0005",
            probe={"classification": "NATIVE_EXCEPTION", "build": "PASS",
                   "validation_ok": False}))
        steps.append(control_step(
            "ctl-baseline-fail-mutants", "inflated", failures=2,
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 140, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False},
            mutants={"status": "NOT_RUN", "accepted": False},
            mutants_enabled=True, mutant_dir=str(mutant_dir)))


        # --- Same-line protocol controls (P1 rework) ----------------
        steps.append(control_step(
            "ctl-same-line-duplicate-summary", "same-line-duplicate-summary",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-same-line-duplicate-result", "same-line-duplicate-result",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-same-line-summary-result", "same-line-summary-result",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-same-line-assert-after-result", "same-line-assert-after-result",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(control_step(
            "ctl-same-line-duplicate-same-value", "same-line-duplicate-same-value",
            probe={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                   "declared_count": 140, "declared_fail": 0,
                   "result": "PASS", "validation_ok": False, "run_exit": 0}))

        # --- Consume protocol controls (isomorphic / 同构) ---
        steps.append(consume_control_step(
            "ctl-consume-legal-pass", "legal-pass", expect_exit="zero",
            result="PASS", failures=0,
            consume={"classification": "PASS", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": True, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-legal-repeated-labels", "legal-repeated-labels",
            expect_exit="zero", result="PASS", failures=0,
            consume={"classification": "PASS", "build": "PASS",
                     "declared_count": 3, "declared_fail": 0,
                     "result": "PASS", "validation_ok": True, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-duplicate-same", "duplicate-same",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-pass-then-fail", "pass-then-fail",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-fail-then-pass", "fail-then-pass",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 1,
                     "result": "FAIL", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-result-mismatch", "result-mismatch",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 1, "declared_fail": 1,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-trailing-fail", "trailing-fail",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 1, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))


        steps.append(consume_control_step(
            "ctl-consume-same-line-duplicate-summary", "same-line-duplicate-summary",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-same-line-duplicate-result", "same-line-duplicate-result",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-same-line-summary-result", "same-line-summary-result",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-same-line-assert-after-result", "same-line-assert-after-result",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-same-line-duplicate-same-value", "same-line-duplicate-same-value",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 140, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))

        # Consume gap-fill: the cross-line negatives already proven on Probe.
        steps.append(consume_control_step(
            "ctl-consume-contradictory", "contradictory",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 2, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-summary-result-mismatch", "summary-result-mismatch",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 1, "declared_fail": 0,
                     "result": "FAIL", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-inflated", "inflated",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 140, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-no-summary", "no-summary",
            consume={"classification": "NO_SUMMARY", "build": "PASS",
                     "validation_ok": False, "run_exit": 0}))
        steps.append(consume_control_step(
            "ctl-consume-exit-mismatch", "exit-mismatch",
            consume={"classification": "PROTOCOL_MISMATCH", "build": "PASS",
                     "declared_count": 1, "declared_fail": 0,
                     "result": "PASS", "validation_ok": False, "run_exit": 7}))
        steps.append(consume_control_step(
            "ctl-consume-timeout", "timeout", timeout=20,
            consume={"classification": "TIMED_OUT", "build": "PASS",
                     "validation_ok": False}))
        steps.append(consume_control_step(
            "ctl-consume-native-142", "native-142",
            consume={"classification": "NATIVE_EXCEPTION", "build": "PASS",
                     "validation_ok": False}))
        steps.append(consume_control_step(
            "ctl-consume-native-0005", "native-0005",
            consume={"classification": "NATIVE_EXCEPTION", "build": "PASS",
                     "validation_ok": False}))

        # --- Mutant negative: legal baseline -> real mutant started -> 3 lines claiming 140 rejected ---
        steps.append(control_step(
            "ctl-mutant-inflated", "mutant-inflated", failures=1,
            probe={"classification": "PASS", "build": "PASS",
                   "declared_count": 2, "declared_fail": 0,
                   "result": "PASS", "validation_ok": True, "run_exit": 0},
            mutants={"status": "FAIL", "accepted": False, "rejected": True},
            mutants_enabled=True, mutant_dir=str(mutant_dir)))

        # Build-stage controls: a protocol-only toolchain, same real source.
        def build_step(cid: str, compiler_path: str, mode: str | None,
                       build_class: str, timeout: int = 300) -> dict:
            env = {"JUDGE_CONTROL_BUILD_MODE": mode} if mode else None
            return {
                "id": cid, "kind": "CONTROL(build-stage)",
                "source_root": REPO, "compiler": compiler_path,
                "timeout": timeout, "evidence": cli_root / cid / "evidence",
                "proc_timeout": 900, "env": env, "expect_exit": "one",
                "result": "FAIL", "failures": 4,
                "entries": {
                    PROBE: {"classification": build_class,
                            "build": build_class},
                    CONSUME: {"classification": build_class,
                              "build": build_class},
                },
                "desktop": {"ok": False, "probe_build": build_class},
                "mutants": {"status": "NOT_RUN", "accepted": False},
                "mutants_enabled": True, "mutant_dir": str(mutant_dir),
            }

        steps.append(build_step(
            "build-launch-failure", str(dummy), None, "SCRIPT_ERROR"))
        steps.append(build_step(
            "build-fail", matrix["control_compiler"]["path"], "fail",
            "BUILD_FAILED"))
        steps.append(build_step(
            "build-timeout", matrix["control_compiler"]["path"], "timeout",
            "TIMED_OUT", timeout=20))
        steps.append(build_step(
            "build-native", matrix["control_compiler"]["path"], "native",
            "NATIVE_EXCEPTION"))
        steps.append(build_step(
            "build-noexe", matrix["control_compiler"]["path"], "noexe",
            "BUILD_FAILED"))

        # Desktop controls: same GUI probe, real entries, one broken premise
        # each.
        def desktop_step(cid: str, ok: bool, reject: list[str],
                         desktop: str = DESKTOP_DEFAULT,
                         env: dict | None = None) -> dict:
            return {
                "id": cid, "kind": "CONTROL(desktop)",
                "source_root": REPO, "compiler": compiler, "timeout": 300,
                "evidence": cli_root / cid / "evidence",
                "proc_timeout": 900, "env": env,
                "desktop_arg": desktop,
                "expect_exit": "one", "result": "FAIL", "failures": 1,
                "entries": {
                    PROBE: {"classification": "PASS", "build": "PASS",
                            "declared_count": 140, "declared_fail": 0,
                            "result": "PASS", "validation_ok": True},
                    CONSUME: {"classification": "PASS", "build": "PASS",
                              "declared_count": 11, "declared_fail": 0,
                              "result": "PASS", "validation_ok": True},
                },
                "desktop_check": {"ok": ok, "probe_build": "PASS",
                                  "reject": reject},
            }

        # A nonexistent desktop kills the product children themselves, so the
        # same-GUI negative is also an entry-level native exit, not a silent
        # fallback to the inherited desktop.
        bogus_step = desktop_step(
            "desktop-bogus", False, ["exit_zero"],
            desktop=r"winsta0\mc-no-such-desktop")
        bogus_step["failures"] = 3
        bogus_step["entries"] = {
            PROBE: {"classification": "NATIVE_EXCEPTION", "build": "PASS",
                    "run_exit": 0xC0000142, "validation_ok": False},
            CONSUME: {"classification": "NATIVE_EXCEPTION", "build": "PASS",
                      "run_exit": 0xC0000142, "validation_ok": False},
        }
        bogus_step["desktop_check"]["record_exit"] = 0xC0000142
        steps.append(bogus_step)
        steps.append(desktop_step(
            "desktop-query-fail", False, ["exit_zero"],
            env={"JUDGE_DESKTOP_PROBE_MODE": "query-fail"}))
        steps.append(desktop_step(
            "desktop-none-values", False, ["valid_names"],
            env={"JUDGE_DESKTOP_PROBE_MODE": "none-values"}))
        steps.append(desktop_step(
            "desktop-empty", False, ["one_line_two_segments"],
            env={"JUDGE_DESKTOP_PROBE_MODE": "empty"}))
        steps.append(desktop_step(
            "desktop-wrong-request", False, ["matches_request"],
            env={"JUDGE_DESKTOP_PROBE_MODE": "wrong"}))

        # Same evidence directory: first failure, then a later success. The
        # first run-NNN must survive untouched.
        same_dir = cli_root / "same-dir" / "evidence"
        same_first = desktop_step(
            "same-dir-first", False, ["exit_zero"],
            desktop=r"winsta0\mc-no-such-desktop")
        same_first["evidence"] = same_dir
        same_first["failures"] = 3
        same_first["entries"] = {
            PROBE: {"classification": "NATIVE_EXCEPTION", "build": "PASS",
                    "run_exit": 0xC0000142, "validation_ok": False},
            CONSUME: {"classification": "NATIVE_EXCEPTION", "build": "PASS",
                      "run_exit": 0xC0000142, "validation_ok": False},
        }
        same_first["desktop_check"]["record_exit"] = 0xC0000142
        steps.append(same_first)
        same_second = {
            "id": "same-dir-second", "kind": "REAL",
            "source_root": REPO, "compiler": compiler, "timeout": 300,
            "evidence": same_dir, "proc_timeout": 900,
            "expect_exit": "zero", "result": "PASS", "failures": 0,
            "entries": {
                PROBE: {"classification": "PASS", "build": "PASS",
                        "declared_count": 140, "declared_fail": 0,
                        "result": "PASS", "validation_ok": True},
                CONSUME: {"classification": "PASS", "build": "PASS",
                          "declared_count": 11, "declared_fail": 0,
                          "result": "PASS", "validation_ok": True},
            },
            "desktop": {"ok": True, "probe_build": "PASS"},
        }
        steps.append(same_second)

        same_first_record = None
        for spec in steps:
            rec = run_cli_step(spec, out)
            record_step(matrix, spec, rec, "CLI")
            if spec["id"] == "same-dir-first":
                same_first_record = rec
            if spec["id"] == "same-dir-second":
                # The first failure is still on disk, byte for byte.
                first_root = Path(same_first_record[2]["run_root"])
                first_summary = first_root / "run-summary.json"
                checks = []
                add(checks, "same-dir.run-001-exists", first_summary.exists())
                add(checks, "same-dir.run-002-exists",
                    Path(rec[2]["run_root"]).name == "run-002",
                    Path(rec[2]["run_root"]).name)
                first_result = None
                if first_summary.exists():
                    first_result = json.loads(
                        first_summary.read_text(encoding="utf-8")).get("result")
                add(checks, "same-dir.run-001-still-fail",
                    first_result == "FAIL", first_result)
                add(checks, "same-dir.run-001-hash-unchanged",
                    sha256_file(first_summary) ==
                    same_first_record[2]["run_summary_sha256"])
                step = matrix["steps"][-1]
                step["checks"].extend(checks)
                step["failures"] = [c["check"] for c in step["checks"]
                                    if not c["ok"]]
                step["status"] = "PASS" if not step["failures"] else "FAIL"

        # Self-check: the companion command, same native boundary. Its desktop
        # probe is built from the SAME frozen tree the real entries used.
        frozen_root = Path(real_summary["run_root"]) / "frozen"
        self_dir = out / "selfcheck"
        self_dir.mkdir()
        self_rec = invoke_proc(
            "selfcheck", [PY, str(SELFCHECK), "--compiler", compiler,
                          "--source-root", str(frozen_root),
                          "--out", str(self_dir)], REPO, self_dir, 600,
            DESKTOP_DEFAULT)
        checks = []
        add(checks, "selfcheck.exited",
            self_rec.get("execution_status") == "EXITED",
            self_rec.get("execution_status"))
        add(checks, "selfcheck.not_timed_out", not self_rec.get("timed_out"))
        add(checks, "selfcheck.exit", self_rec.get("exit_unsigned") == 0,
            self_rec.get("exit_unsigned"))
        summary_path = self_dir / "selfcheck-summary.json"
        add(checks, "selfcheck.summary-present", summary_path.exists())
        self_summary = {}
        if summary_path.exists():
            self_summary = json.loads(summary_path.read_text(encoding="utf-8"))
            add(checks, "selfcheck.result",
                self_summary.get("result") == "PASS",
                self_summary.get("result"))
            add(checks, "selfcheck.fail", self_summary.get("fail") == 0,
                self_summary.get("fail"))
            add(checks, "selfcheck.total>=24",
                (self_summary.get("total") or 0) >= 24,
                self_summary.get("total"))
            original = self_summary.get("original_24") or {}
            missing = [k for k in original if original.get(k) != "PASS"]
            add(checks, "selfcheck.original-24", not missing, missing)
            add(checks, "selfcheck.desktop",
                all((self_summary.get("desktop") or {}).values()),
                self_summary.get("desktop"))
            frozen_self = next(
                (x for x in (real_summary.get("source_manifest") or [])
                 if x.get("path", "").endswith("Run-JudgeSelfCheck.py")), {})
            add(checks, "selfcheck.frozen-identity",
                bool(frozen_self)
                and self_summary.get("tool_sha256") == frozen_self.get("sha256"),
                self_summary.get("tool_sha256"))
        finalize_record(self_rec, self_dir,
                        "SELFCHECK_ACCEPTED" if all(c["ok"] for c in checks)
                        else "SELFCHECK_REJECTED")
        step = {
            "id": "selfcheck", "kind": "SELFCHECK",
            "command": [str(x) for x in [PY, SELFCHECK, "--compiler",
                                         compiler, "--source-root",
                                         str(frozen_root),
                                         "--out", str(self_dir)]],
            "evidence": str(self_dir),
            "selfcheck_summary_sha256": sha256_file(summary_path)
            if summary_path.exists() else "",
            "outcome": self_summary,
            "checks": checks,
            "failures": [c["check"] for c in checks if not c["ok"]],
            "status": "PASS" if all(c["ok"] for c in checks) else "FAIL",
        }
        matrix["steps"].append(step)

    except Exception:
        matrix["script_error"] = traceback.format_exc()
        print(matrix["script_error"])

    finally:
        matrix["failures"] = sum(
            1 for step in matrix["steps"] if step["status"] != "PASS")
        if matrix["script_error"]:
            matrix["failures"] += 1
        matrix["result"] = "PASS" if matrix["failures"] == 0 else "FAIL"
        matrix["utc_end"] = utcnow()
        (out / "matrix-summary.json").write_text(
            json.dumps(matrix, indent=2, ensure_ascii=False),
            encoding="utf-8")

    print("")
    for step in matrix["steps"]:
        print(f'{step["id"]}: {step["status"]}'
              + ("" if step["status"] == "PASS"
                 else "  " + ",".join(step["failures"])))
    print(f"matrix summary: {out / 'matrix-summary.json'}")
    print(f"RESULT: {matrix['result']}")
    return 0 if matrix["result"] == "PASS" else 1


def run_cli_step(spec: dict, out: Path) -> tuple[dict, dict, dict]:
    step_dir = out / "launch" / spec["id"]
    step_dir.mkdir(parents=True, exist_ok=True)
    evidence = Path(spec["evidence"])
    evidence.mkdir(parents=True, exist_ok=True)
    argv = [PY, str(ENTRY), "--source-root", str(spec["source_root"]),
            "--evidence-dir", str(evidence), "--compiler", spec["compiler"],
            "--timeout", str(spec["timeout"])]
    if spec.get("desktop_arg"):
        argv += ["--desktop", spec["desktop_arg"]]
    if spec.get("mutants_enabled"):
        argv += ["--mutants", "--mutant-dir",
                 str(spec.get("mutant_dir", DEFAULT_MUTANTS))]
    rec = invoke_proc(spec["id"], argv, REPO, step_dir, spec["proc_timeout"],
                      DESKTOP_DEFAULT, env=spec.get("env"))
    run_root, summary = load_run(evidence)
    checks: list[dict] = []
    verify_cli_step(checks, summary, spec, rec)
    # Steps whose desktop expectation lives under a different key.
    if "desktop_check" in spec:
        check_desktop(checks, summary, spec["desktop_check"])
    status = "PASS" if all(c["ok"] for c in checks) else "FAIL"
    finalize_record(rec, step_dir, "STEP_ACCEPTED" if status == "PASS"
                    else "STEP_REJECTED")
    return rec, summary, {
        "status": status, "checks": checks, "run_root": run_root,
        "rec": rec, "evidence": evidence,
        "run_summary_sha256": sha256_file(run_root / "run-summary.json")
        if run_root and (run_root / "run-summary.json").exists() else "",
    }


def record_step(matrix: dict, spec: dict, rec: tuple, kind: str) -> None:
    proc, summary, extra = rec
    checks = extra["checks"]
    step = {
        "id": spec["id"],
        "kind": spec.get("kind", kind),
        "source_root": str(spec["source_root"]),
        "compiler": spec["compiler"],
        "desktop_requested": proc.get("desktop_requested"),
        "environment_overrides": spec.get("env") or {},
        "command": proc.get("command"),
        "process": {
            "execution_status": proc.get("execution_status"),
            "exit_unsigned": proc.get("exit_unsigned"),
            "timed_out": proc.get("timed_out"),
            "process_started": proc.get("process_started"),
            "final_classification": proc.get("classification"),
            "finalized": proc.get("finalized"),
            "stdout_sha256": proc.get("stdout_sha256"),
            "stderr_sha256": proc.get("stderr_sha256"),
        },
        "evidence": str(extra["evidence"]),
        "run_root": str(extra["run_root"]) if extra["run_root"] else None,
        "run_summary_sha256": extra["run_summary_sha256"],
        "outcome": outcome(summary),
        "checks": checks,
        "failures": [c["check"] for c in checks if not c["ok"]],
        "status": extra["status"],
    }
    matrix["steps"].append(step)
    print(f'{spec["id"]}: {extra["status"]}  exit='
          f'{proc.get("exit_unsigned")} result={step["outcome"].get("result")}')


if __name__ == "__main__":
    sys.exit(main())
